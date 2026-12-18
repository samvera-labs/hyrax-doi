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
      #   every definition when a profile declares it under several keys, by name; a compound
      #   field's subproperty is named `<compound>.<subproperty>`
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
        # Only its work classes count, since the gem gives DOIs to Hyrax::Work alone.
        def from_profile(profile)
          properties = Definitions.named(profile&.dig('properties'))
          work_classes = Array(profile&.dig('classes')&.keys).select { |name| work_class(name.to_s)&.<=(Hyrax::Work) }
          coverage = work_classes.index_with do |class_name|
            properties.select { |_, definitions| definitions.any? { |d| Array(Definitions.dig(d, 'available_on', 'class')).include?(class_name) } }.keys
          end
          new(properties:, coverage:, source: :profile)
        end

        # Without flexible metadata a work type's attributes are on its class, each with the
        # definition Hyrax's schema loader stored in its type's metadata, which is what Hyrax
        # reads to display it. An attribute the class declares itself has none.
        def from_work_types
          works = Hyrax.config.registered_curation_concern_types.filter_map { |name| work_class(name)&.new }
          coverage = works.to_h { |work| [work.class.name, %w[doi doi_requested_state].select { |name| work.respond_to?(name) }] }
          properties = works.flat_map { |work| work.class.schema.flat_map { |key| [[key.name.to_s, definition_on(work, key)], *subproperties_of(key)] } }
                            .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
          new(properties:, coverage:)
        end

        private

        # An application moving to Valkyrie registers a work type under its older name, which
        # may still be the ActiveFedora class, and keeps the Valkyrie one as <Name>Resource.
        # The older class is loaded only when there is no Resource class, since it may no
        # longer load.
        def work_class(name)
          ["#{name}Resource", name].lazy.map(&:safe_constantize).find { |klass| klass.is_a?(Class) && klass < Hyrax::Resource }
        end

        # Hyrax's schema loader keeps a compound field's subproperties in its definition.
        def subproperties_of(key)
          subproperties = Definitions.dig(key.meta, 'subproperties')
          subproperties.is_a?(Hash) ? subproperties.map { |name, definition| ["#{key.name}.#{name}", definition] } : []
        end

        # Only the type decides whether doi_requested_state holds several values, whatever its
        # definition says: Valkyrie gives a multivalued attribute an empty Array, a single one nil.
        def definition_on(work, key)
          return key.meta unless key.name == :doi_requested_state

          key.meta.merge('multiple' => work.doi_requested_state.is_a?(Array))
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

        # Every definition of each profile property, under its `name:` if it has one, as
        # Hyrax::FlexibleSchema names properties. Hyrax may have turned the keys into symbols.
        # A compound field's subproperty is named for each compound it belongs to, since
        # Hyrax gives it no attribute of its own but still indexes it. A definition that is
        # not a Hash is skipped, as Hyrax's own validators skip it.
        def named(definitions)
          definitions.to_h.each_with_object({}) do |(key, definition), named|
            next unless definition.is_a?(Hash)

            name = (definition['name'] || key).to_s
            compounds = Array(dig(definition, 'available_on', 'properties'))
            (compounds.empty? ? [name] : compounds.map { |compound| "#{compound}.#{name}" })
              .each { |full_name| (named[full_name] ||= []) << definition }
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
