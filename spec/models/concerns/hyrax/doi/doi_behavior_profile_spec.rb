# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::DOIBehavior, 'on work types given doi by a metadata profile',
               skip: (Hyrax.config.flexible? ? false : 'needs flexible metadata') do
  let(:doi_definitions) do
    {
      'doi' => { 'available_on' => { 'class' => ['Monograph'] }, 'data_type' => 'array',
                 'display_label' => { 'default' => 'DOI' },
                 'property_uri' => 'http://purl.org/ontology/bibo/doi',
                 'range' => 'http://www.w3.org/2001/XMLSchema#string', 'indexing' => %w[doi_ssim doi_tesim],
                 'view' => { 'render_as' => 'doi', 'html_dl' => true } },
      'doi_requested_state' => { 'available_on' => { 'class' => ['Monograph'] }, 'data_type' => 'string',
                                 'display_label' => { 'default' => 'DOI status' },
                                 'cardinality' => { 'minimum' => 0, 'maximum' => 1 },
                                 'property_uri' => 'http://samvera.org/ns/hyrax/doi#doi_requested_state',
                                 'range' => 'http://www.w3.org/2001/XMLSchema#string',
                                 'indexing' => %w[doi_requested_state_ssi] }
    }
  end

  before do
    profile = YAML.safe_load_file(Hyrax::Schema.m3_schema_loader.config_paths.first)
    profile['properties'].merge!(doi_definitions)
    Hyrax::FlexibleSchema.create!(profile:)
    Hyrax::Current.flexible_schema = nil
  end

  after { Hyrax::Current.flexible_schema = nil }

  it 'holds a DOI on a work type the profile gives doi, through a save and reload' do
    work = Monograph.new(title: ['A monograph'])
    expect(work).to be_doi_enabled

    work.doi_value = ['10.5072/abc123']
    work.doi_requested_state = 'findable'
    saved = Hyrax.persister.save(resource: work)
    reloaded = Hyrax.query_service.find_by(id: saved.id)

    expect(reloaded.held_dois).to eq ['10.5072/abc123']
    expect(reloaded.doi_requested_state).to eq 'findable'
  end

  it 'holds no DOI on a work type the profile does not give doi' do
    work = GenericWork.new(title: ['A generic work'])

    expect(work).not_to be_doi_enabled
    expect(work.held_dois).to be_empty
  end
end
