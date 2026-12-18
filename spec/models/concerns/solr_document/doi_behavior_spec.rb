# frozen_string_literal: true
require 'rails_helper'
require 'hyrax/doi/spec/shared_specs'

describe 'Hyrax::DOI::SolrDocument::DOIBehavior' do
  let(:solr_document_class) do
    Class.new(SolrDocument) do
      include Hyrax::DOI::SolrDocument::DOIBehavior
    end
  end

  it_behaves_like 'a DOI-enabled solr document'

  it 'keeps a reader the application defined before the gem was included' do
    application_document = Class.new do
      include Blacklight::Solr::Document
      def doi = ['from the application']
    end
    application_document.include(Hyrax::DOI::SolrDocument::DOIBehavior, Hyrax::DOI::SolrDocument::DataCiteDOIBehavior)

    document = application_document.new('doi_state_ssi' => 'findable')
    expect(document.doi).to eq ['from the application']
    expect(document.doi_state).to eq 'findable'
  end
end
