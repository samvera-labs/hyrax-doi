# frozen_string_literal: true
require 'rails_helper'

RSpec.describe "the README's m3 profile sample" do
  let(:sample_properties) do
    readme = Hyrax::DOI::Engine.root.join('README.md').read
    YAML.safe_load(readme[/### Giving a work type DOIs.*?```yaml\n(.*?)```/m, 1]).fetch('properties')
  end
  let(:profile_without_doi) do
    YAML.safe_load(File.read(Hyrax::Engine.root.join('config', 'metadata_profiles', 'm3_profile.yaml'))).tap do |profile|
      profile['classes']['Monograph'] = profile['classes']['Hyrax::Work']
    end
  end
  let(:profile) { profile_without_doi.deep_dup.tap { |profile| profile['properties'].merge!(sample_properties) } }

  def validation_errors(profile)
    Hyrax::FlexibleSchemaValidatorService.new(profile:).tap(&:validate!).errors
  end

  it 'defines both DOI properties' do
    expect(sample_properties.keys).to contain_exactly('doi', 'doi_requested_state')
  end

  # Hyrax's bundled profile does not pass Hyrax's own validation in every test app, so the
  # sample is held to adding no errors of its own.
  it "adds no errors to Hyrax's profile validation" do
    expect(validation_errors(profile)).to match_array validation_errors(profile_without_doi)
  end

  it "passes the gem's own check with nothing to warn about" do
    check = Hyrax::DOI::PropertyCheck.from_profile(profile)

    expect(check.errors).to be_empty
    expect(check.warnings).to be_empty
  end
end
