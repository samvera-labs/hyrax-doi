# frozen_string_literal: true
module Hyrax
  module DOI
    class DataCiteSerializer
      # Required for a registered or findable DOI. Draft DOIs need none of it.
      REQUIRED = %w[creators titles publisher publicationYear resourceTypeGeneral].freeze

      # Where each DataCite field reads from when the profile declares nothing.
      DEFAULT_SOURCES = {
        'creators' => :creator,
        'titles' => :title,
        'publisher' => :publisher,
        'publicationYear' => :date_created,
        'resourceTypeGeneral' => :resource_type,
        'descriptions' => :description,
        'subjects' => :keyword
      }.freeze

      # The work fields feeding DataCite's required set, for a caller that needs to name
      # them before a save -- the deposit form warns about blanks. Resolved through the
      # work's mapping, so a repository that feeds publicationYear from something other
      # than date_created gets its own field named.
      def self.required_work_fields(work)
        sources = DEFAULT_SOURCES.merge(mapping_for(work))
        REQUIRED.filter_map { |field| sources[field] }.uniq
      end

      # `datacite_mapping` keys on the work's attribute definitions, inverted to DataCite
      # field => work field, so which field feeds which is metadata rather than code. Hyrax
      # keeps each definition, from an m3 profile or a schema, under the attribute's own
      # name and only on the classes it applies to; a profile's are on the work itself, a
      # schema's on its class. Absent from Hyrax's own; adopters add it.
      def self.mapping_for(work)
        return {} unless work.class.respond_to?(:schema)

        (work.singleton_class.schema || work.class.schema).each_with_object({}) do |key, mapping|
          target = key.meta.is_a?(Hash) && key.meta['datacite_mapping']
          mapping[target.to_s] = key.name.to_sym if target.present?
        end
      end

      def initialize(work, url: nil)
        @work = work
        @url = url
      end

      # Descriptions and subjects are sent even when empty: DataCite keeps any field an update
      # leaves out, so omitting them would keep ones the work no longer has.
      def to_attributes
        {
          titles:,
          creators:,
          publisher:,
          publicationYear: publication_year,
          types: DataCiteResourceTypes.types_for(resource_type_general),
          url:
        }.compact_blank.merge(descriptions:, subjects:)
      end

      # Which required fields a work cannot supply, so a caller can say so before
      # DataCite rejects the submission.
      def missing_required
        REQUIRED.reject { |field| required_value_present?(field) }
      end

      private

      attr_reader :work, :url

      def titles
        values_for('titles').map { |title| { title: title.to_s } }
      end

      # An extractor's empty answer stands: only nil means read the field. Memoized, since an
      # extractor may query something and both checking and sending read the answer.
      def creators
        @creators ||= begin
          extracted = extractor_for(:creator)&.call(work)
          names = extracted.nil? ? values_for('creators') : Array.wrap(extracted)
          names.map { |name| as_named(name) }.select { |creator| named?(creator) }
        end
      end

      def publisher
        return @publisher if defined?(@publisher)

        extracted = extractor_for(:publisher)&.call(work)
        publisher = as_named(extracted.nil? ? values_for('publisher').first : extracted)
        @publisher = (publisher if named?(publisher))
      end

      def as_named(value)
        return value if value.is_a?(Hash)

        { name: value.to_s } unless value.is_a?(Array)
      end

      # DataCite requires a name for every creator and for the publisher.
      def named?(entry)
        entry.is_a?(Hash) && (entry[:name] || entry['name']).present?
      end

      # The source may be a full date or an EDTF string, so the year is extracted rather than
      # parsed. Nil when there is none: guessing a publication year would put a wrong date on
      # a permanent public record. So only four digits standing alone count, not part of a
      # longer number or an EDTF `Y` year, and a year before the common era counts as none.
      def publication_year
        date = values_for('publicationYear').first.to_s.strip
        date[/(?<![[:alnum:]])\d{4}(?!\d)/]&.to_i unless date.start_with?('-')
      end

      def resource_type_general
        values_for('resourceTypeGeneral').first.presence
      end

      def descriptions
        values_for('descriptions').map { |text| { description: text.to_s, descriptionType: 'Abstract' } }
      end

      def subjects
        values_for('subjects').map { |term| { subject: term.to_s } }
      end

      def source_for(datacite_field)
        (@mapping ||= self.class.mapping_for(work))[datacite_field] || DEFAULT_SOURCES[datacite_field]
      end

      def values_for(datacite_field)
        source = source_for(datacite_field)
        return [] if source.blank?

        Array.wrap(work.try(source)).compact_blank
      end

      def extractor_for(field)
        Hyrax::DOI.config.public_send("#{field}_extractor")
      end

      # Reads what the payload will actually carry, not the raw field: an extractor may supply
      # creators or a publisher the work has no field for, and that counts as present.
      def required_value_present?(field)
        case field
        when 'creators' then creators.present?
        when 'publisher' then publisher.present?
        when 'publicationYear' then publication_year.present?
        when 'resourceTypeGeneral' then resource_type_general.present?
        else values_for(field).any?
        end
      end
    end
  end
end
