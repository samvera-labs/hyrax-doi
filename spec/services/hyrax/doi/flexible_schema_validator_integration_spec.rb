# frozen_string_literal: true
require 'rails_helper'

RSpec.describe 'DOI checks within Hyrax::FlexibleSchemaValidatorService' do
  let(:profile) { YAML.safe_load(File.read(Hyrax::Engine.root.join('config', 'metadata_profiles', 'm3_profile.yaml'))) }
  let(:no_doi) { I18n.t('hyrax.doi.property_check.warnings.no_doi') }

  it 'warns once that a profile without doi turns DOIs off' do
    service = Hyrax::FlexibleSchemaValidatorService.new(profile:)

    service.validate!

    expect(service.warnings.count(no_doi)).to eq 1
  end

  it 'refuses a profile that indexes another property to a field the gem writes' do
    profile['properties']['title']['indexing'] = Array(profile['properties']['title']['indexing']) + ['doi_ssim']
    service = Hyrax::FlexibleSchemaValidatorService.new(profile:)

    service.validate!

    expect(service.errors)
      .to include(I18n.t('hyrax.doi.property_check.errors.index_key_taken', property: 'title', key: 'doi_ssim'))
  end
end
