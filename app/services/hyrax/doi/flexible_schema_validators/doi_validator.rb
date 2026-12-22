# frozen_string_literal: true
module Hyrax
  module DOI
    module FlexibleSchemaValidators
      # Runs Hyrax::DOI::PropertyCheck against an m3 profile, adding what it finds to the lists
      # it is given. Errors stop Hyrax saving the profile; warnings are shown with it.
      class DOIValidator
        def initialize(profile:, errors:, warnings: [])
          @profile = profile
          @errors = errors
          @warnings = warnings
        end

        def validate!
          check = Hyrax::DOI::PropertyCheck.from_profile(@profile)
          @errors.concat(check.errors)
          @warnings.concat(check.warnings)
        end
      end
    end
  end
end
