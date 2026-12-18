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

  describe 'a work that keeps its DOI among other identifiers' do
    before do
      stub_const('SharedIdentifierWork', Class.new(Hyrax::Work) do
        def self.name = 'SharedIdentifierWork'
        include Hyrax::DOI::DOIBehavior
        holds_doi_in :local_identifier
      end)
    end

    let(:work) { SharedIdentifierWork.new(local_identifier: ['ISBN 978-0-00-000000-0', '10.5072/abc']) }
    let(:form_class) do
      Class.new(Hyrax::Forms::ResourceForm(SharedIdentifierWork)) do
        include Hyrax::DOI::DOIFormBehavior
        property :local_identifier
      end
    end
    let(:form) { form_class.new(work) }

    it 'shows only the DOI on the DOI tab' do
      expect(form.doi).to eq ['10.5072/abc']
    end

    it 'keeps the other identifiers when the DOI tab is saved' do
      form.validate(doi: ['10.5072/abc'], doi_mode: 'existing')
      form.sync

      expect(work.local_identifier).to contain_exactly('ISBN 978-0-00-000000-0', '10.5072/abc')
    end

    it 'keeps edits made to the other identifiers elsewhere on the form' do
      form.validate(local_identifier: ['ISBN 978-1-11-111111-1', '10.5072/abc'], doi_mode: 'none')
      form.sync

      expect(work.local_identifier).to contain_exactly('ISBN 978-1-11-111111-1', '10.5072/abc')
    end

    context 'when the work holds more DOIs than the tab shows' do
      let(:work) do
        SharedIdentifierWork.new(local_identifier: ['ISBN 978-0-00-000000-0', '10.5072/abc', '10.5072/def'])
      end

      it 'keeps the DOIs the tab does not show when the shown one is changed' do
        form.validate(doi: ['10.5072/new'], doi_mode: 'existing')
        form.sync

        expect(work.local_identifier).to contain_exactly('ISBN 978-0-00-000000-0', '10.5072/new', '10.5072/def')
      end

      it 'keeps one copy of a DOI typed over another in different capitals' do
        form.validate(doi: ['10.5072/DEF'], doi_mode: 'existing')
        form.sync

        expect(work.local_identifier).to contain_exactly('ISBN 978-0-00-000000-0', '10.5072/DEF')
      end

      it 'keeps each DOI once when the tab is saved unchanged' do
        form.validate(doi: ['10.5072/abc'], doi_mode: 'none')
        form.sync

        expect(work.local_identifier).to contain_exactly('ISBN 978-0-00-000000-0', '10.5072/abc', '10.5072/def')
      end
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
