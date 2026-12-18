# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::Engine do
  it 'gives every work type the DOI behaviors, which do nothing on one without doi' do
    expect(Hyrax::Work.ancestors).to include(Hyrax::DOI::DOIBehavior, Hyrax::DOI::DataCiteDOIBehavior)
  end

  it "gives the application's SolrDocument the DOI fields" do
    expect(SolrDocument.ancestors)
      .to include(Hyrax::DOI::SolrDocument::DOIBehavior, Hyrax::DOI::SolrDocument::DataCiteDOIBehavior)
  end

  it "gives Hyrax's work page presenter the DOI readers" do
    expect(Hyrax::WorkShowPresenter.ancestors)
      .to include(Hyrax::DOI::DOIPresenterBehavior, Hyrax::DOI::DataCiteDOIPresenterBehavior)
  end

  describe '.register_registrar' do
    def registering(registrars)
      config = Struct.new(:identifier_registrars).new(registrars)
      described_class.register_registrar(config)
      config.identifier_registrars
    end

    it 'registers the DataCite registrar' do
      expect(registering({})[:datacite]).to be Hyrax::DOI::DataCiteRegistrar
    end

    it 'replaces its own registrar left over from before a code reload' do
      stale = Class.new { def self.name = 'Hyrax::DOI::DataCiteRegistrar' }

      expect(registering({ datacite: stale })[:datacite]).to be Hyrax::DOI::DataCiteRegistrar
    end

    it 'keeps a registrar the application registered itself' do
      custom = Class.new { def self.name = 'LocalRegistrar' }

      expect(registering({ datacite: custom })[:datacite]).to be custom
    end
  end

  describe 'where Hyrax looks for metadata schemas' do
    let(:paths) { Hyrax.config.schema_loader_config_search_paths.map(&:to_s) }

    it "includes the gem's own doi.yaml" do
      expect(paths).to include(described_class.root.to_s)
    end

    it "looks in the application first, so the application's doi.yaml wins" do
      expect(paths.index(Rails.root.to_s)).to be < paths.index(described_class.root.to_s)
    end

    it 'gets the gem back when an application initializer replaces the list' do
      original = Hyrax.config.schema_loader_config_search_paths.dup
      Hyrax.config.schema_loader_config_search_paths = [Rails.root, Hyrax::Engine.root]

      Rails.application.reloader.prepare!

      expect(paths).to include(described_class.root.to_s)
    ensure
      Hyrax.config.schema_loader_config_search_paths = original
    end
  end

  describe 'the DOI profile validator' do
    let(:registered_name) { 'Hyrax::DOI::FlexibleSchemaValidators::RegisteredDOIValidator' }

    it "is registered in Hyrax's validator list where Hyrax keeps one, rather than prepended" do
      expect(Hyrax.config.flexible_schema_validators).to include(registered_name)
      expect(Hyrax::FlexibleSchemaValidatorService.ancestors.map(&:name))
        .not_to include('Hyrax::DOI::FlexibleSchemaValidatorServiceDecorator')
    end

    it 'is registered once however many times the application reloads' do
      2.times { Rails.application.reloader.prepare! }

      expect(Hyrax.config.flexible_schema_validators.count(registered_name)).to eq 1
    end

    it "is prepended onto the service where Hyrax keeps no list, as in Hyrax 5.3.0" do
      hyrax_config = Struct.new(:schema_loader_config_search_paths).new([])
      service = Class.new { def validate!; end }

      described_class.register_profile_validator(hyrax_config:, service:)

      expect(service.ancestors).to include(Hyrax::DOI::FlexibleSchemaValidatorServiceDecorator)
    end
  end
end
