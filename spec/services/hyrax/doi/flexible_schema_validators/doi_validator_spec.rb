# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::FlexibleSchemaValidators::DOIValidator do
  let(:errors) { [] }
  let(:warnings) { [] }

  def validate(profile)
    described_class.new(profile:, errors:, warnings:).validate!
  end

  it "adds the profile's problems to the lists it is given" do
    profile = { 'classes' => { 'Monograph' => {} },
                'properties' => { 'title' => { 'available_on' => { 'class' => ['Monograph'] }, 'indexing' => %w[doi_ssim] } } }

    validate(profile)

    expect(errors).to eq [I18n.t('hyrax.doi.property_check.errors.index_key_taken', property: 'title', key: 'doi_ssim')]
    expect(warnings).to eq [I18n.t('hyrax.doi.property_check.warnings.no_doi')]
  end

  it 'treats a missing profile as one without doi' do
    validate(nil)

    expect(errors).to be_empty
    expect(warnings).to eq [I18n.t('hyrax.doi.property_check.warnings.no_doi')]
  end
end
