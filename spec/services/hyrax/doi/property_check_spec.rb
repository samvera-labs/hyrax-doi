# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::PropertyCheck do
  subject(:check) { described_class.new(properties:, coverage:) }

  let(:doi) { { 'multiple' => true, 'index_keys' => %w[doi_ssim doi_tesim], 'view' => { 'render_as' => 'doi' } } }
  let(:requested_state) { { 'multiple' => false, 'index_keys' => %w[doi_requested_state_ssi] } }
  let(:properties) { { 'title' => { 'index_keys' => %w[title_tesim] }, 'doi' => doi, 'doi_requested_state' => requested_state } }
  let(:coverage) { { 'Monograph' => %w[title doi doi_requested_state], 'Image' => %w[title] } }

  def message(severity, key, **opts)
    I18n.t("hyrax.doi.property_check.#{severity}.#{key}", **opts)
  end

  it 'finds nothing wrong with complete definitions' do
    expect(check.errors).to be_empty
    expect(check.warnings).to be_empty
  end

  describe 'a property indexed to a field the gem writes' do
    before { properties['identifier'] = { 'indexing' => %w[identifier_tesim doi_ssim] } }

    it 'is an error' do
      expect(check.errors).to eq [message(:errors, :index_key_taken, property: 'identifier', key: 'doi_ssim')]
    end
  end

  it "is an error for anything to index to the provider's own state" do
    doi['index_keys'] += ['doi_state_ssi']

    expect(check.errors).to eq [message(:errors, :index_key_taken, property: 'doi', key: 'doi_state_ssi')]
  end

  describe 'a doi_requested_state that holds several values' do
    it 'is an error when marked multiple' do
      requested_state['multiple'] = true
      expect(check.errors).to eq [message(:errors, :requested_state_multiple)]
    end

    it 'is an error when its cardinality has no maximum, as Hyrax reads it' do
      properties['doi_requested_state'] = { 'cardinality' => { 'minimum' => 0 } }
      expect(check.errors).to eq [message(:errors, :requested_state_multiple)]
    end

    it 'is fine with a maximum of one' do
      properties['doi_requested_state'] = { 'cardinality' => { 'minimum' => 0, 'maximum' => 1 } }
      expect(check.errors).to be_empty
    end
  end

  it 'warns when no work type has doi' do
    coverage['Monograph'] = %w[title]

    expect(check.warnings).to eq [message(:warnings, :no_doi)]
  end

  it 'warns when doi is not displayed as a DOI' do
    doi['view'] = { 'html_dl' => true }

    expect(check.warnings).to eq [message(:warnings, :doi_not_rendered)]
  end

  it 'warns about work types with doi but no doi_requested_state' do
    coverage['Image'] = %w[doi]

    expect(check.warnings).to eq [message(:warnings, :requested_state_missing, classes: 'Image')]
  end

  describe '.from_profile' do
    let(:profile) do
      { 'classes' => { 'MonographResource' => {}, 'CollectionResource' => {} },
        'properties' => {
          'doi' => { 'available_on' => { 'class' => ['MonographResource'] }, 'indexing' => %w[doi_ssim],
                     'view' => { 'render_as' => 'doi' }, 'data_type' => 'array' },
          'doi_requested_state' => { 'available_on' => { 'class' => ['MonographResource'] },
                                     'cardinality' => { 'maximum' => 1 } }
        } }
    end

    before do
      stub_const('MonographResource', Class.new(Hyrax::Work))
      stub_const('ImageResource', Class.new(Hyrax::Work))
      stub_const('CollectionResource', Class.new(Hyrax::PcdmCollection))
    end

    it 'reads which classes have each property from available_on' do
      check = described_class.from_profile(profile)

      expect(check.errors).to be_empty
      expect(check.warnings).to be_empty
    end

    it 'counts only work classes, since the gem gives DOIs to works alone' do
      %w[doi doi_requested_state].each do |name|
        profile['properties'][name]['available_on']['class'] = ['CollectionResource']
      end

      expect(described_class.from_profile(profile).warnings).to eq [message(:warnings, :no_doi)]
    end

    it 'counts a class the profile does not declare as having nothing' do
      profile['properties']['doi']['available_on']['class'] = ['NotInProfile']

      expect(described_class.from_profile(profile).warnings).to include(message(:warnings, :no_doi))
    end

    describe "doi_requested_state's number of values, read by Hyrax's profile rule" do
      let(:requested_state) { profile['properties']['doi_requested_state'] }

      it 'is fine with a string data_type and no maximum' do
        requested_state.replace('available_on' => { 'class' => ['MonographResource'] },
                                'data_type' => 'string', 'cardinality' => { 'minimum' => 0 })

        expect(described_class.from_profile(profile).errors).to be_empty
      end

      it 'is an error when marked multi_value' do
        requested_state.replace('available_on' => { 'class' => ['MonographResource'] }, 'multi_value' => true)

        expect(described_class.from_profile(profile).errors).to eq [message(:errors, :requested_state_multiple)]
      end

      it 'is an error with an array data_type, whatever multiple says' do
        requested_state.merge!('data_type' => 'array', 'multiple' => false)

        expect(described_class.from_profile(profile).errors).to eq [message(:errors, :requested_state_multiple)]
      end
    end

    describe 'properties named with a name: alias' do
      before do
        profile['classes']['ImageResource'] = {}
        profile['properties']['image_doi'] =
          profile['properties']['doi'].merge('name' => 'doi', 'available_on' => { 'class' => ['ImageResource'] })
        profile['properties']['image_doi_requested_state'] =
          profile['properties']['doi_requested_state'].merge('name' => 'doi_requested_state',
                                                             'available_on' => { 'class' => ['ImageResource'] })
      end

      it 'treats them as the property they name' do
        check = described_class.from_profile(profile)

        expect(check.errors).to be_empty
        expect(check.warnings).to be_empty
      end

      it 'checks each definition of the property' do
        profile['properties']['image_doi_requested_state']['data_type'] = 'array'

        expect(described_class.from_profile(profile).errors).to eq [message(:errors, :requested_state_multiple)]
      end
    end

    describe "a compound field's subproperty, which Hyrax gives no attribute of its own" do
      let(:subproperty) do
        { 'data_type' => 'array', 'available_on' => { 'class' => ['MonographResource'], 'properties' => ['contact'] } }
      end

      it 'is not checked under its name: alias' do
        profile['properties']['contact_state'] = subproperty.merge('name' => 'doi_requested_state')

        expect(described_class.from_profile(profile).errors).to be_empty
      end

      it 'is not checked under its key' do
        profile['properties']['doi_requested_state'] = subproperty

        expect(described_class.from_profile(profile).errors).to be_empty
      end

      it 'is an error when indexed to a field the gem writes, named for its compound field' do
        profile['properties']['contact_doi'] = subproperty.merge('name' => 'doi', 'indexing' => %w[doi_ssim])

        expect(described_class.from_profile(profile).errors)
          .to eq [message(:errors, :index_key_taken, property: 'contact.doi', key: 'doi_ssim')]
      end
    end

    it 'checks a definition under a symbol key and one under a name: alias as the same property' do
      profile['properties'] = {
        'image_state' => { 'name' => 'doi_requested_state', 'data_type' => 'array',
                           'available_on' => { 'class' => ['MonographResource'] } }
      }.merge(profile['properties']).symbolize_keys

      expect(described_class.from_profile(profile).errors).to eq [message(:errors, :requested_state_multiple)]
    end

    describe 'malformed definitions, which Hyrax reports itself' do
      it 'warns rather than raising when view is not a mapping' do
        profile['properties']['doi']['view'] = 'doi'

        expect(described_class.from_profile(profile).warnings).to eq [message(:warnings, :doi_not_rendered)]
      end

      it 'does not raise when available_on is not a mapping' do
        profile['properties']['notes'] = { 'available_on' => 'MonographResource' }

        expect(described_class.from_profile(profile).errors).to be_empty
      end

      it 'does not raise when cardinality is not a mapping' do
        profile['properties']['doi_requested_state']['cardinality'] = []

        expect(described_class.from_profile(profile).errors).to be_empty
      end

      it 'does not raise when the maximum is not a number' do
        profile['properties']['doi_requested_state']['cardinality'] = { 'maximum' => [] }

        expect(described_class.from_profile(profile).errors).to be_empty
      end
    end

    it 'skips a property with no definition, as Hyrax does, rather than raising' do
      profile['properties']['notes'] = nil

      expect(described_class.from_profile(profile).errors).to be_empty
    end

    it 'warns that DOIs are off for a profile without doi' do
      expect(described_class.from_profile({ 'classes' => {}, 'properties' => {} }).warnings)
        .to eq [message(:warnings, :no_doi)]
    end
  end

  describe '.from_work_types' do
    def register(*names)
      allow(Hyrax.config).to receive(:registered_curation_concern_types).and_return(names)
    end

    def work_type(name, &block)
      stub_const(name, Class.new(Hyrax::Work, &block))
    end

    it "reads each registered work type's attributes as its schema defines them" do
      work_type('SchemaDOIWork') { include Hyrax::Schema(:doi) }
      register('SchemaDOIWork')

      check = described_class.from_work_types

      expect(check.errors).to be_empty
      expect(check.warnings).to be_empty
    end

    it 'reads the Resource class of a work type registered under its older name' do
      stub_const('LegacyWork', Class.new)
      work_type('LegacyWorkResource') { include Hyrax::Schema(:doi) }
      register('LegacyWork')

      expect(described_class.from_work_types.warnings).to be_empty
    end

    it 'reads the Resource class without loading the older one, which may no longer load' do
      work_type('BrokenWorkResource') { include Hyrax::Schema(:doi) }
      allow(ActiveSupport::Inflector).to receive(:safe_constantize).and_call_original
      allow(ActiveSupport::Inflector).to receive(:safe_constantize).with('BrokenWork')
                                                                   .and_raise(NameError.new('uninitialized constant ActiveFedora', :ActiveFedora))
      register('BrokenWork')

      expect(described_class.from_work_types.warnings).to be_empty
    end

    it 'warns when a work type declares doi itself, without a definition that displays it' do
      work_type('PlainDOIWork') do
        attribute :doi, Valkyrie::Types::Array.of(Valkyrie::Types::String)
        attribute :doi_requested_state, Valkyrie::Types::String
      end
      register('PlainDOIWork')

      expect(described_class.from_work_types.warnings).to eq [message(:warnings, :doi_not_rendered)]
    end

    it 'is an error for a work type that declares doi_requested_state multivalued on its class' do
      work_type('ArrayStateWork') do
        attribute :doi, Valkyrie::Types::Array.of(Valkyrie::Types::String)
        attribute :doi_requested_state, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      end
      register('ArrayStateWork')

      expect(described_class.from_work_types.errors).to eq [message(:errors, :requested_state_multiple)]
    end

    describe 'a schema of its own' do
      let(:search_path) { Pathname(Dir.mktmpdir) }

      def write_schema(name, attributes)
        search_path.join('config', 'metadata').mkpath
        search_path.join('config', 'metadata', "#{name}.yaml").write({ 'attributes' => attributes }.to_yaml)
      end

      before do
        allow(Hyrax.config).to receive(:schema_loader_config_search_paths)
          .and_return([search_path, *Hyrax.config.schema_loader_config_search_paths])
      end

      after { FileUtils.rm_rf(search_path) }

      it "reads a definition under its name: alias, as Hyrax's schema loader does" do
        write_schema('aliased_doi', 'image_doi' => { 'name' => 'doi', 'type' => 'string', 'multiple' => true,
                                                     'view' => { 'render_as' => 'doi' } },
                                    'image_state' => { 'name' => 'doi_requested_state', 'type' => 'string' })
        work_type('AliasedDOIWork') { include Hyrax::Schema(:aliased_doi) }
        register('AliasedDOIWork')

        check = described_class.from_work_types

        expect(check.errors).to be_empty
        expect(check.warnings).to be_empty
      end

      it "does not check a compound field's subproperty, which Hyrax gives no attribute of its own" do
        write_schema('compound_doi', 'contact' => { 'type' => 'hash', 'multiple' => true },
                                     'contact_state' => { 'name' => 'doi_requested_state', 'type' => 'string',
                                                          'multiple' => true,
                                                          'available_on' => { 'properties' => ['contact'] } })
        work_type('CompoundDOIWork') do
          include Hyrax::Schema(:doi)
          include Hyrax::Schema(:compound_doi)
        end
        register('CompoundDOIWork')

        expect(described_class.from_work_types.errors).to be_empty
      end

      it "is an error for a compound field's subproperty indexed to a field the gem writes" do
        write_schema('compound_index', 'contact' => { 'type' => 'hash', 'multiple' => true },
                                       'contact_doi' => { 'name' => 'doi', 'type' => 'string', 'index_keys' => %w[doi_ssim],
                                                          'available_on' => { 'properties' => ['contact'] } })
        work_type('CompoundIndexWork') do
          include Hyrax::Schema(:doi)
          include Hyrax::Schema(:compound_index)
        end
        register('CompoundIndexWork')

        expect(described_class.from_work_types.errors)
          .to eq [message(:errors, :index_key_taken, property: 'contact.doi', key: 'doi_ssim')]
      end
    end

    it 'warns when no registered work type has doi' do
      register('Hyrax::Work')

      expect(described_class.from_work_types.warnings).to eq [message(:warnings, :no_doi)]
    end
  end
end
