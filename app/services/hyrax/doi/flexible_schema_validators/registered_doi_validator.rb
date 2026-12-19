# frozen_string_literal: true
module Hyrax
  module DOI
    module FlexibleSchemaValidators
      # Runs DOIValidator as one of the validators in Hyrax.config.flexible_schema_validators.
      #
      # Does not subclass Hyrax::FlexibleSchemaValidators::BaseValidator, which Hyrax 5.3.0
      # lacks, so that this file still loads there.
      class RegisteredDOIValidator
        Violation = Struct.new(:severity, :message) do
          def error? = severity == :error
          def warning? = severity == :warning
        end

        def initialize(context)
          @context = context
        end

        def validate!
          errors = []
          warnings = []
          DOIValidator.new(profile: @context.profile, errors:, warnings:).validate!
          @violations = errors.map { |message| Violation.new(:error, message) } +
                        warnings.map { |message| Violation.new(:warning, message) }
        end

        def violations
          @violations || []
        end
      end
    end
  end
end
