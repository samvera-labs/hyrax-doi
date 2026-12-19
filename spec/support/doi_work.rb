# frozen_string_literal: true

# A DOI-enabled work type shared by the specs. It defines the two properties itself, as a host
# application's work type does.
#
# A real named class rather than an anonymous one built per example: Valkyrie stores
# `internal_resource` when a resource is saved and resolves it back through `const_get`, so a
# `Class.new` -- even one given a `name` -- cannot round-trip through the persister.
class DOIWork < Hyrax::Work
  attribute :doi, Valkyrie::Types::Array.of(Valkyrie::Types::String)
  attribute :doi_requested_state, Valkyrie::Types::String
end
