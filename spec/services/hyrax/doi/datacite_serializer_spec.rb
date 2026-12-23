# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::DataCiteSerializer do
  before do
    stub_const('SerializedWork', Class.new(Hyrax::Work) do
      def self.name = 'SerializedWork'
      include Hyrax::DOI::DOIBehavior
      include Hyrax::DOI::DataCiteDOIBehavior
      attribute :creator, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :publisher, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :date_created, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :resource_type, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :description, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :keyword, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :contributor, Valkyrie::Types::Array.of(Valkyrie::Types::String)
    end)
  end

  let(:work) do
    SerializedWork.new(title: ['Example Work'], creator: ['Smith, Jane'],
                       publisher: ['Example University Library'],
                       date_created: ['2026-03-15'], resource_type: ['Dataset'])
  end

  let(:url) { 'https://repo.example.edu/concern/serialized_works/abc123' }

  subject(:payload) { described_class.new(work, url:).to_attributes }

  after { Hyrax::DOI.reset_config! }

  describe 'the fields DataCite requires' do
    it 'includes titles' do
      expect(payload[:titles]).to eq [{ title: 'Example Work' }]
    end

    it 'includes creators' do
      expect(payload[:creators]).to eq [{ name: 'Smith, Jane' }]
    end

    it 'includes publisher' do
      expect(payload[:publisher]).to eq({ name: 'Example University Library' })
    end

    it 'reduces a date to a publication year' do
      expect(payload[:publicationYear]).to eq 2026
    end

    ['2026', '2026-03-15', '2026~', '03/15/2026', 'March 15, 2026', '2026-2027'].each do |date|
      it "reads the year 2026 from #{date.inspect}" do
        work.date_created = [date]
        expect(payload[:publicationYear]).to eq 2026
      end
    end

    ['Y170000002', '-0044', 'c2026', '20260315', '202X'].each do |date|
      it "reports no year for #{date.inspect} rather than a wrong one" do
        work.date_created = [date]
        expect(described_class.new(work).missing_required).to include('publicationYear')
      end
    end

    it 'sends a resource type on DataCite\'s list as its general type' do
      expect(payload[:types]).to eq(resourceTypeGeneral: 'Dataset')
    end

    %w[Poster Presentation].each do |type|
      it "sends #{type}, added in DataCite's schema 4.7, as its general type" do
        work.resource_type = [type]

        expect(payload[:types]).to eq(resourceTypeGeneral: type)
      end
    end

    it 'matches a resource type to DataCite\'s list regardless of case and spacing' do
      work.resource_type = ['journal article']

      expect(payload[:types]).to eq(resourceTypeGeneral: 'JournalArticle', resourceType: 'journal article')
    end

    ['Dataset2', 'Book 2', 'Text/Plain'].each do |type|
      it "sends #{type.inspect} as Other, since only case and spacing are ignored" do
        work.resource_type = [type]

        expect(payload[:types]).to eq(resourceTypeGeneral: 'Other', resourceType: type)
      end
    end

    it 'sends a resource type DataCite does not list as Other, keeping its own name' do
      work.resource_type = ['Masters Thesis']

      expect(payload[:types]).to eq(resourceTypeGeneral: 'Other', resourceType: 'Masters Thesis')
    end

    it 'includes the url' do
      expect(payload[:url]).to eq url
    end
  end

  describe 'optional fields' do
    it 'includes descriptions when present' do
      work.description = ['An abstract.']
      expect(payload[:descriptions]).to eq [{ description: 'An abstract.', descriptionType: 'Abstract' }]
    end

    it 'includes subjects when present' do
      work.keyword = %w[alpha beta]
      expect(payload[:subjects]).to eq [{ subject: 'alpha' }, { subject: 'beta' }]
    end

    it 'sends empty descriptions and subjects, since DataCite keeps any field an update leaves out' do
      expect(payload).to include(descriptions: [], subjects: [])
    end
  end

  # A registered or findable DOI is a permanent public record, so a blank required field is
  # reported for the depositor to fill rather than papered over with a sentinel or a guess --
  # the identifier cannot be withdrawn once it exists.
  describe 'when required fields are blank' do
    let(:work) { SerializedWork.new(title: ['Nothing Else']) }

    it 'omits creators rather than sending a placeholder name' do
      expect(payload[:creators]).to be_blank
    end

    it 'omits the publisher rather than sending a placeholder name' do
      expect(payload[:publisher]).to be_blank
    end

    it 'omits the publication year rather than guessing the current one' do
      expect(payload[:publicationYear]).to be_blank
    end

    it 'omits the resource type rather than defaulting it' do
      expect(payload.dig(:types, :resourceTypeGeneral)).to be_blank
    end

    it 'names every blank required field' do
      expect(described_class.new(work, url: 'https://example.org/x').missing_required)
        .to include('creators', 'publisher', 'publicationYear', 'resourceTypeGeneral')
    end
  end

  describe 'a configurable extractor' do
    it 'takes precedence over the default reading' do
      Hyrax::DOI.configure do |config|
        config.creator_extractor = ->(_work) { [{ name: 'Derived, Author' }] }
      end

      expect(payload[:creators]).to eq [{ name: 'Derived, Author' }]
    end

    it 'wraps plain names as creators' do
      Hyrax::DOI.configure do |config|
        config.creator_extractor = ->(_work) { ['Derived, Author', { name: 'Given, Hash' }] }
      end

      expect(payload[:creators]).to eq [{ name: 'Derived, Author' }, { name: 'Given, Hash' }]
    end

    it 'can supply the publisher too' do
      Hyrax::DOI.configure do |config|
        config.publisher_extractor = ->(_work) { { name: 'Repository Name' } }
      end

      expect(payload[:publisher]).to eq({ name: 'Repository Name' })
    end

    it 'leaves creators missing when it returns none, rather than reading the field' do
      Hyrax::DOI.configure { |config| config.creator_extractor = ->(_work) { [] } }

      expect(payload).not_to have_key(:creators)
      expect(described_class.new(work).missing_required).to include('creators')
    end

    it 'leaves the publisher missing when it returns an empty one, rather than reading the field' do
      Hyrax::DOI.configure { |config| config.publisher_extractor = ->(_work) { {} } }

      expect(payload).not_to have_key(:publisher)
      expect(described_class.new(work).missing_required).to include('publisher')
    end

    [[], ['Listed, Publisher'], ' '].each do |answer|
      it "reports the publisher missing when it returns #{answer.inspect}, which is not one name" do
        Hyrax::DOI.configure { |config| config.publisher_extractor = ->(_work) { answer } }

        expect(payload).not_to have_key(:publisher)
        expect(described_class.new(work).missing_required).to include('publisher')
      end
    end

    it 'is called once per serializer, though checking and sending both read its answer' do
      calls = Hash.new(0)
      Hyrax::DOI.configure do |config|
        config.creator_extractor = lambda do |_work|
          calls[:creator] += 1
          ['Derived, Author']
        end
        config.publisher_extractor = lambda do |_work|
          calls[:publisher] += 1
          nil
        end
      end
      serializer = described_class.new(work, url:)

      serializer.missing_required
      serializer.to_attributes

      expect(calls).to eq(creator: 1, publisher: 1)
    end

    it 'drops creators with a blank name, which DataCite requires' do
      Hyrax::DOI.configure do |config|
        config.creator_extractor = ->(_work) { [{ name: '' }, { 'name' => ' ' }, 'Kept, Author', { 'name' => 'Kept, Too' }] }
      end

      expect(payload[:creators]).to eq [{ name: 'Kept, Author' }, { 'name' => 'Kept, Too' }]
    end

    it 'reports creators missing when every name is blank' do
      Hyrax::DOI.configure { |config| config.creator_extractor = ->(_work) { [{ name: '' }] } }

      expect(described_class.new(work).missing_required).to include('creators')
    end

    it 'reports the publisher missing when its name is blank' do
      Hyrax::DOI.configure { |config| config.publisher_extractor = ->(_work) { { 'name' => '' } } }

      expect(described_class.new(work).missing_required).to include('publisher')
    end
  end

  describe "reading datacite_mapping from the work's attribute definitions" do
    before do
      stub_const('MappedWork', Class.new(SerializedWork) do
        attribute :author_names, Valkyrie::Types::Array.of(Valkyrie::Types::String).meta('datacite_mapping' => 'creators')
      end)
    end

    let(:work) { MappedWork.new(title: ['A Work'], creator: ['Smith, Jane'], author_names: ['Mapped, Person']) }

    it 'takes the source field a definition names' do
      expect(payload[:creators]).to eq [{ name: 'Mapped, Person' }]
    end

    it 'falls back to the conventional field when no definition names one' do
      expect(described_class.new(SerializedWork.new(creator: ['Smith, Jane'])).to_attributes[:creators])
        .to eq [{ name: 'Smith, Jane' }]
    end

    it 'reads no mapping from an object without attribute definitions' do
      expect(described_class.required_work_fields(Struct.new(:title).new)).to include(:creator)
    end

    it 'names the mapped field among those a deposit form should not leave blank' do
      expect(described_class.required_work_fields(work)).to include(:author_names)
      expect(described_class.required_work_fields(work)).not_to include(:creator)
    end
  end

  describe 'a datacite_mapping in the metadata profile',
           skip: (Hyrax.config.flexible? ? false : 'needs flexible metadata') do
    def mapped_property(classes, **definition)
      { 'available_on' => { 'class' => classes }, 'datacite_mapping' => 'creators', 'data_type' => 'array',
        'display_label' => { 'default' => 'Mapped' }, 'property_uri' => 'http://example.org/ns/mapped',
        'range' => 'http://www.w3.org/2001/XMLSchema#string' }.merge(definition.stringify_keys)
    end

    before do
      profile = YAML.safe_load_file(Hyrax::Schema.m3_schema_loader.config_paths.first)
      profile['properties'].merge!('monograph_authors' => mapped_property(['Monograph'], name: 'author_names'),
                                   'photographer' => mapped_property(['GenericWork']))
      Hyrax::FlexibleSchema.create!(profile:)
      Hyrax::Current.flexible_schema = nil
    end

    after { Hyrax::Current.flexible_schema = nil }

    it "reads the field under its name: alias, from the work's own class only" do
      work = Monograph.new(title: ['A monograph'])
      work.author_names = ['Mapped, Person']

      expect(described_class.new(work).to_attributes[:creators]).to eq [{ name: 'Mapped, Person' }]
    end
  end

  describe 'missing required metadata' do
    let(:work) { SerializedWork.new(title: ['Only a title']) }

    it 'reports nothing missing for a complete work' do
      complete = SerializedWork.new(title: ['T'], creator: ['C'], publisher: ['P'],
                                    date_created: ['2026'], resource_type: ['Dataset'])
      expect(described_class.new(complete, url:).missing_required).to be_empty
    end
  end
end
