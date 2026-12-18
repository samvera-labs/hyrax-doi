# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::Engine do
  describe 'where Hyrax looks for metadata schemas' do
    let(:paths) { Hyrax.config.schema_loader_config_search_paths.map(&:to_s) }

    it "includes the gem's own doi.yaml" do
      expect(paths).to include(described_class.root.to_s)
    end

    it "looks in the application first, so the application's doi.yaml wins" do
      expect(paths.index(Rails.root.to_s)).to be < paths.index(described_class.root.to_s)
    end
  end
end
