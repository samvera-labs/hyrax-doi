# frozen_string_literal: true
require 'rails_helper'

RSpec.describe 'config/metadata/doi.yaml' do
  let(:work_class) do
    Class.new(Hyrax::Work) do
      include Hyrax::Schema(:doi)
      include Hyrax::DOI::DOIBehavior
      include Hyrax::DOI::DataCiteDOIBehavior
    end
  end

  it 'has the show page display the DOI as a link' do
    definitions = Hyrax::Schema.simple_schema_loader.view_definitions_for(schema: work_class.schema)

    expect(definitions['doi']).to include('render_as' => 'doi')
  end
end
