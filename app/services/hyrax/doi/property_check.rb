# frozen_string_literal: true
module Hyrax
  module DOI
    # Checks the `doi` and `doi_requested_state` definitions the gem relies on. The host
    # defines both, in its m3 profile or its work types' schemas, and the gem only reads
    # them, so a definition it cannot use has to be caught here.
    #
    # Works on attribute definitions as an m3 profile property or a YAML schema attribute
    # writes them.
    class PropertyCheck
      # The Solr fields the gem's indexer writes, and the one property allowed to index to
      # each. Hyrax's schema indexer runs after the gem's, so any other property indexed
      # to one of these would overwrite it.
      GEM_INDEX_KEYS = {
        'doi_ssim' => 'doi',
        'doi_tesim' => 'doi',
        'doi_requested_state_ssi' => 'doi_requested_state',
        'doi_state_ssi' => nil
      }.freeze

      # @param properties [Hash{String => Hash, Array<Hash>}] each property's definition, or
      #   every definition when a profile declares it under several keys, by name
      # @param coverage [Hash{String => Array<String>}] the properties each work type has
      # @param source [Symbol] :schema or :profile, which decide differently whether a
      #   definition holds several values
      def initialize(properties:, coverage:, source: :schema)
        @properties = properties.to_h.to_h { |name, definitions| [name.to_s, Array.wrap(definitions)] }
        @coverage = coverage.to_h.transform_values { |names| Array(names).map(&:to_s) }
        @source = source
      end

      class << self
        def for_current_setup
          Hyrax.config.flexible? ? from_profile(Hyrax::FlexibleSchema.current_version) : from_work_types
        end

        # A profile gives a property to the classes its available_on names, among those the
        # profile declares, under its `name:` if it has one, as Hyrax::FlexibleSchema does.
        def from_profile(profile)
          properties = Definitions.named(profile&.dig('properties'), profile: true)
          coverage = Array(profile&.dig('classes')&.keys).index_with do |class_name|
            properties.select { |_, definitions| definitions.any? { |d| Array(Definitions.dig(d, 'available_on', 'class')).include?(class_name) } }.keys
          end
          new(properties:, coverage:, source: :profile)
        end

        # Without flexible metadata a work type's attributes are on its class, and usually
        # defined in the YAML schemas Hyrax loads. A class may also declare one itself, and
        # Valkyrie gives a multivalued attribute an empty Array where a single one is nil.
        def from_work_types
          works = Hyrax.config.registered_curation_concern_types.filter_map { |name| work_class(name)&.new }
          coverage = works.to_h { |work| [work.class.name, %w[doi doi_requested_state].select { |name| work.respond_to?(name) }] }
          properties = schema_attributes
          properties['doi_requested_state'] = [*properties['doi_requested_state'], { 'multiple' => true }] if
            works.any? { |work| work.try(:doi_requested_state).is_a?(Array) }
          new(properties:, coverage:)
        end

        private

        # An application moving to Valkyrie registers a work type under its older name, which
        # may still be the ActiveFedora class, and keeps the Valkyrie one as <Name>Resource.
        def work_class(name)
          ["#{name}Resource", name].map(&:safe_constantize).find { |klass| klass.is_a?(Class) && klass < Hyrax::Resource }
        end

        # Every definition in the schema files Hyrax would load. A file shadows one of the same
        # name in a later search path, as it does when Hyrax loads it, but different files
        # may each define a property, for different work types.
        def schema_attributes
          files = Hyrax.config.schema_loader_config_search_paths.flat_map do |path|
            Dir[File.join(path.to_s, 'config', 'metadata', '*.yaml')]
          end
          files.uniq { |file| File.basename(file) }
               .map { |file| Definitions.named(YAML.safe_load_file(file).to_h['attributes']) }
               .reduce({}) { |all, named| all.merge(named) { |_, earlier, later| earlier + later } }
        end
      end

      def errors
        @errors ||= index_key_errors + requested_state_errors
      end

      def warnings
        @warnings ||= [*no_doi_warning, *doi_view_warning, *requested_state_warning]
      end

      private

      attr_reader :properties, :coverage, :source

      def index_key_errors
        properties.flat_map do |name, definitions|
          definitions.flat_map { |definition| index_keys(definition) }.uniq.filter_map do |key|
            next unless GEM_INDEX_KEYS.key?(key) && GEM_INDEX_KEYS[key] != name

            message(:errors, :index_key_taken, property: name, key:)
          end
        end
      end

      def requested_state_errors
        multiple = properties.fetch('doi_requested_state', []).any? { |definition| Definitions.multiple?(definition, profile: source == :profile) }
        multiple ? [message(:errors, :requested_state_multiple)] : []
      end

      def no_doi_warning
        message(:warnings, :no_doi) if doi_classes.empty?
      end

      def doi_view_warning
        return if doi_classes.empty? || properties['doi'].blank?

        rendered = properties['doi'].all? { |definition| Definitions.dig(definition, 'view', 'render_as').to_s == 'doi' }
        message(:warnings, :doi_not_rendered) unless rendered
      end

      def requested_state_warning
        missing = doi_classes.reject { |class_name| coverage[class_name].include?('doi_requested_state') }
        message(:warnings, :requested_state_missing, classes: missing.to_sentence) if missing.any?
      end

      def doi_classes
        @doi_classes ||= coverage.select { |_, names| names.include?('doi') }.keys
      end

      def index_keys(definition)
        Array(definition['indexing'] || definition['index_keys']).map(&:to_s)
      end

      def message(severity, key, **opts)
        I18n.t("hyrax.doi.property_check.#{severity}.#{key}", **opts)
      end

      # Reads attribute definitions as Hyrax does, without raising on a malformed one, which
      # Hyrax's own profile validators report.
      module Definitions
        module_function

        # Every definition of each attribute, under its `name:` if it has one, as both
        # Hyrax::SchemaLoader and Hyrax::FlexibleSchema name attributes, except that a profile
        # keys a compound field's subproperty by its key. A definition that is not a Hash is
        # skipped, as Hyrax's own profile validators skip it.
        def named(definitions, profile: false)
          definitions.to_h.each_with_object({}) do |(key, definition), named|
            next unless definition.is_a?(Hash)

            subproperty = profile && Array(dig(definition, 'available_on', 'properties')).present?
            (named[subproperty ? key : (definition['name'] || key)] ||= []) << definition
          end
        end

        # Hyrax's rules for whether an attribute holds several values: Hyrax::SchemaLoader's
        # for a schema, and Hyrax::FlexibleSchema's for a profile, which ignores `multiple`.
        def multiple?(definition, profile:)
          if profile
            return definition['data_type'] == 'array' if definition.key?('data_type')
            return definition['multi_value'] if definition.key?('multi_value')
          else
            return definition['multiple'] if definition.key?('multiple')
            return true if definition['data_type'] == 'array'
          end
          return false unless (cardinality = definition['cardinality']).is_a?(Hash)

          maximum = cardinality['maximum']
          maximum.nil? || (maximum.respond_to?(:to_i) && maximum.to_i > 1)
        end

        def dig(definition, *keys)
          keys.reduce(definition) { |value, key| value.is_a?(Hash) ? value[key] : nil }
        end
      end
    end
  end
end
