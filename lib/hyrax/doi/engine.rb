# frozen_string_literal: true

module Hyrax
  module DOI
    class Engine < ::Rails::Engine
      isolate_namespace Hyrax::DOI

      config.before_configuration do
        # Fix camelizing of paths for autoloading
        # With this hyrax/doi/datacite_client -> Hyrax::DOI::DataCiteClient
        ActiveSupport::Inflector.inflections(:en) do |inflect|
          inflect.acronym 'DOI'
          inflect.acronym 'DataCite'
        end
      end

      # Lets a non-flex application `include Hyrax::Schema(:doi)` and pick up
      # config/metadata/doi.yaml from this gem. Added after the application's root because
      # the first match wins, so the application can still shadow it with its own doi.yaml.
      def self.add_schema_search_path(paths = Hyrax.config.schema_loader_config_search_paths)
        return if paths.include?(root)

        app_index = paths.index { |path| path.to_s == Rails.root.to_s }
        app_index ? paths.insert(app_index + 1, root) : paths.push(root)
      end

      # Includes each module unless the class already has it, so a host that still includes
      # one itself is unaffected.
      def self.include_once(target, *modules)
        modules.each { |mod| target.include(mod) unless target.ancestors.include?(mod) }
      end

      # Every work type gets the DOI behaviors, which do nothing on one without a `doi`
      # property, so installing the gem needs no change to a work type's class.
      config.to_prepare do
        Hyrax::DOI::Engine.include_once(Hyrax::Work, Hyrax::DOI::DOIBehavior, Hyrax::DOI::DataCiteDOIBehavior)
      end

      initializer 'hyrax_doi.schema_search_path' do
        Hyrax::DOI::Engine.add_schema_search_path
      end

      # to_prepare runs after the application's initializers, so this restores the search
      # path if one of them replaced the list.
      config.to_prepare do
        Hyrax::DOI::Engine.add_schema_search_path
      end
    end
  end
end
