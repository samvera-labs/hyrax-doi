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

      # An engine cannot add to the host's application.js or application.css, so name the
      # gem's assets as their own entry points. Without this they ship but are never served,
      # which is why the DOI tab's buttons did nothing in an application that had not
      # required them by hand.
      initializer 'hyrax_doi.assets.precompile' do |app|
        app.config.assets.precompile += %w[hyrax/doi/doi_form.js hyrax/doi/doi_form.css]
      end

      # Allow flipflop to load config/features.rb from the Hyrax gem:
      initializer 'configure' do
        Flipflop::FeatureLoader.current.append(self)
      end

      # Registers itself so installing the gem is enough. Hyrax ships an empty registrar
      # hash and its own generator only writes one into a host initializer, which is easy
      # to skip and leaves minting silently unavailable.
      initializer 'hyrax_doi.register_registrars' do
        config.to_prepare { Hyrax::DOI::Engine.register_registrar }
      end

      # Matched by name, since a code reload leaves the entry pointing at the class from
      # before it; a registrar the application put there itself is kept.
      def self.register_registrar(hyrax_config = Hyrax.config)
        registrar = Hyrax::DOI::DataCiteRegistrar
        current = hyrax_config.identifier_registrars[:datacite]
        return unless current.nil? || current.try(:name) == registrar.name

        hyrax_config.identifier_registrars = hyrax_config.identifier_registrars.merge(datacite: registrar)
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

      # SolrDocument is the application's own class, so it is looked up rather than named.
      # The presenter reads the DOI fields from it.
      config.to_prepare do
        solr_document = 'SolrDocument'.safe_constantize
        if solr_document
          Hyrax::DOI::Engine.include_once(solr_document, Hyrax::DOI::SolrDocument::DOIBehavior,
                                          Hyrax::DOI::SolrDocument::DataCiteDOIBehavior)
        end
        Hyrax::DOI::Engine.include_once(Hyrax::WorkShowPresenter,
                                        Hyrax::DOI::DOIPresenterBehavior, Hyrax::DOI::DataCiteDOIPresenterBehavior)
      end

      # Hyrax 5.3.0 keeps no list of profile validators, so there the gem prepends onto
      # the service instead.
      def self.register_profile_validator(hyrax_config: Hyrax.config, service: Hyrax::FlexibleSchemaValidatorService)
        if hyrax_config.respond_to?(:flexible_schema_validators)
          name = 'Hyrax::DOI::FlexibleSchemaValidators::RegisteredDOIValidator'
          hyrax_config.flexible_schema_validators += [name] unless hyrax_config.flexible_schema_validators.include?(name)
        else
          require 'hyrax/doi/flexible_schema_validator_service_decorator'
          decorator = Hyrax::DOI::FlexibleSchemaValidatorServiceDecorator
          service.prepend(decorator) unless service.ancestors.include?(decorator)
        end
      end

      # Drawn after the application's own routes, so an application that already mounts the
      # engine keeps its mount rather than failing on a second route named hyrax_doi. An
      # application whose routes end in a catch-all has to mount it above that route itself.
      def self.mount_routes(route_set)
        route_set.append do
          mount Hyrax::DOI::Engine, at: '/doi', as: 'hyrax_doi' unless route_set.named_routes.key?(:hyrax_doi)
        end
      end

      initializer 'hyrax_doi.routes' do |app|
        Hyrax::DOI::Engine.mount_routes(app.routes)
      end

      initializer 'hyrax_doi.schema_search_path' do
        Hyrax::DOI::Engine.add_schema_search_path
      end

      # to_prepare runs after the application's initializers, so this also restores the
      # search path if one of them replaced the list, and it survives a dev reload, which
      # discards and redefines the Hyrax constants.
      config.to_prepare do
        Hyrax::DOI::Engine.add_schema_search_path
        Hyrax::DOI::Engine.register_profile_validator
      end

      # Every work form gets the DOI fields, which read and write nothing for a work type
      # without doi. Included in Hyrax's work form base before any form class is built from
      # it: a Reform form copies its parent's properties when it is subclassed.
      config.to_prepare do
        Hyrax::DOI::Engine.include_once(Hyrax::Forms::PcdmObjectForm,
                                        Hyrax::DOI::DOIFormBehavior, Hyrax::DOI::DataCiteDOIFormBehavior)
      end

      # Contributes the DOI tab and its display rules to Hyrax's helper seams. Wired here
      # rather than left to the install generator: a host that skips the generator would
      # otherwise get a working registrar with no UI reaching it.
      config.to_prepare do
        # Prepended, not included, so form_tabs_for and field_visible? reach Hyrax's
        # implementations through super. A plain helper include would replace each method
        # rather than wrap it, dropping Hyrax's own tabs and visibility checks.
        { Hyrax::WorkFormHelper => Hyrax::DOI::WorkFormHelper,
          Hyrax::AttributesHelper => Hyrax::DOI::AttributesHelper }.each do |target, mod|
          target.prepend(mod) unless target.ancestors.include?(mod)
        end
      end

      config.to_prepare do
        lookup = Hyrax::Indexers::ResourceIndexer.singleton_class
        mixin = Hyrax::DOI::Indexers::IndexerLookup
        lookup.prepend(mixin) unless lookup.ancestors.include?(mixin)
      end

      config.after_initialize do
        # Subscribed rather than added as a transaction step: Hyrax documents its publisher
        # as an extension point, while Transactions::Container is not one -- Hyrax's own
        # redirects feature had to edit core to add a step there.
        Hyrax.publisher.subscribe(Hyrax::DOI::PublisherListener.new)

        # Prepend our views in front of Hyrax but after the main app, so they have precedence
        # but can still be overridden
        my_engine_root = Hyrax::DOI::Engine.root.to_s
        hyrax_engine_root = Hyrax::Engine.root.to_s
        paths = ActionController::Base.view_paths.collect(&:to_s)
        hyrax_view_path = paths.detect { |path| path.match(%r{^#{hyrax_engine_root}}) }
        paths.insert(paths.index(hyrax_view_path), File.join(my_engine_root, 'app', 'views')) if hyrax_view_path

        ActionController::Base.view_paths = paths.uniq
      end
    end
  end
end
