# frozen_string_literal: true
require 'rails_helper'

RSpec.describe 'DOI routes' do
  routes { Hyrax::DOI::Engine.routes }

  it 'reserves a draft DOI by POST only' do
    expect(post: '/create_draft_doi').to be_routable
    expect(get: '/create_draft_doi').not_to be_routable
  end

  it 'reads a DOI for autofill by GET, which changes nothing' do
    expect(get: '/autofill').to be_routable
  end

  describe 'mounting the engine' do
    def mount_paths(route_set)
      route_set.routes.select { |route| route.name == 'hyrax_doi' }.map { |route| route.path.spec.to_s }
    end

    it 'mounts it at /doi in the application without the application mounting it' do
      expect(mount_paths(Rails.application.routes)).to eq ['/doi']
    end

    it 'keeps the mount of an application that already mounts it' do
      route_set = ActionDispatch::Routing::RouteSet.new
      Hyrax::DOI::Engine.mount_routes(route_set)
      route_set.draw { mount Hyrax::DOI::Engine, at: '/identifiers', as: 'hyrax_doi' }

      expect(mount_paths(route_set)).to eq ['/identifiers']
    end
  end
end
