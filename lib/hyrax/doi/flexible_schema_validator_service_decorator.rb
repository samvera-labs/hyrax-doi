# frozen_string_literal: true
module Hyrax
  module DOI
    # Appends the DOI profile validator to Hyrax's run, for Hyrax 5.3.0.
    #
    # There Hyrax::FlexibleSchemaValidatorService#validate! is a hardcoded list of calls,
    # so a gem has to prepend. `errors` and `warnings` are public readers over arrays
    # mutated in place, so the validator can append through them. Later Hyrax versions
    # have Hyrax.config.flexible_schema_validators, and the engine registers there instead.
    #
    # Remove this once the gem requires a Hyrax release with that list.
    module FlexibleSchemaValidatorServiceDecorator
      def validate!
        super
        Hyrax::DOI::FlexibleSchemaValidators::DOIValidator.new(
          profile:, errors:, warnings:
        ).validate!
      end
    end
  end
end
