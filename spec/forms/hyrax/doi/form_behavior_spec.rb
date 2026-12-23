# frozen_string_literal: true
require 'rails_helper'
require 'hyrax/doi/spec/shared_specs'

RSpec.describe 'DOI form behaviors' do
  let(:work) { DOIWork.new(title: ['Moomin']) }

  describe Hyrax::DOI::DOIFormBehavior do
    let(:form_class) do
      Class.new(Hyrax::Forms::ResourceForm(DOIWork)) do
        include Hyrax::DOI::DOIFormBehavior
      end
    end
    let(:form) { form_class.new(work) }

    it_behaves_like 'a DOI-enabled form'
  end

  describe 'a work holding more DOIs than the tab shows' do
    let(:work) { DOIWork.new(doi: ['10.5072/abc', '10.5072/def']) }
    let(:form) { Hyrax::Forms::ResourceForm(DOIWork).new(work) }

    it 'keeps the DOIs the tab does not show when the shown one is changed' do
      form.validate(doi: ['10.5072/new'], doi_mode: 'existing')
      form.sync

      expect(work.doi).to contain_exactly('10.5072/new', '10.5072/def')
    end

    it 'keeps one copy of a DOI typed over another in different capitals' do
      form.validate(doi: ['10.5072/DEF'], doi_mode: 'existing')
      form.sync

      expect(work.doi).to contain_exactly('10.5072/DEF')
    end

    it 'keeps each DOI once when the tab is saved unchanged' do
      form.validate(doi: ['10.5072/abc'], doi_mode: 'none')
      form.sync

      expect(work.doi).to contain_exactly('10.5072/abc', '10.5072/def')
    end
  end

  describe 'the form Hyrax builds for a work type' do
    it 'has the DOI fields without the application including anything' do
      form = Hyrax::Forms::ResourceForm(DOIWork).new(work)

      form.validate(doi: ['10.5072/built'], doi_mode: 'existing', doi_requested_state: '')
      form.sync

      expect(work.doi).to eq ['10.5072/built']
    end

    it 'saves a work type without doi, ignoring any DOI fields posted' do
      stub_const('PlainFormWork', Class.new(Hyrax::Work) { def self.name = 'PlainFormWork' })
      plain = PlainFormWork.new(title: ['Plain'])
      form = Hyrax::Forms::ResourceForm(PlainFormWork).new(plain)

      form.validate(title: ['Plain'], doi: ['10.5072/ignored'], doi_mode: 'existing', doi_requested_state: 'findable')

      expect { form.sync }.not_to raise_error
      expect(plain.doi_value).to be_empty
    end
  end

  describe Hyrax::DOI::DataCiteDOIFormBehavior do
    let(:form_class) do
      Class.new(Hyrax::Forms::ResourceForm(DOIWork)) do
        include Hyrax::DOI::DOIFormBehavior
        include Hyrax::DOI::DataCiteDOIFormBehavior
      end
    end
    let(:form) { form_class.new(work) }

    it_behaves_like 'a DOI-enabled form'
    it_behaves_like 'a DataCite DOI-enabled form'
  end
end
