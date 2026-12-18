# frozen_string_literal: true
RSpec.shared_examples "a DataCite DOI-enabled solr document" do
  let(:document) { solr_document_class.new(attributes) }
  let(:attributes) { {} }

  describe "doi_requested_state" do
    it 'returns nil if not present' do
      expect(document.doi_requested_state).to eq nil
    end

    context 'when present' do
      let(:doi_requested_state) { 'findable' }
      let(:attributes) { { doi_requested_state_ssi: doi_requested_state } }

      it 'returns doi_requested_state' do
        expect(document.doi_requested_state).to eq doi_requested_state
      end
    end
  end
end
