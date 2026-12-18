# Configuration

Everything here is optional. An application that sets the DataCite environment variables
and runs the generators needs none of it, apart from the profile step under
[Flexible metadata](#flexible-metadata) when `HYRAX_FLEXIBLE=true`.

Configuration goes in `config/initializers/hyrax-doi.rb`, written by
`rails g hyrax:doi:install`.

## Where credentials come from

By default they are read from `DATACITE_PREFIX`, `DATACITE_USERNAME`,
`DATACITE_PASSWORD`, and `DATACITE_MODE`.

An application that already stores provider credentials, in its database, in Vault, or in
Rails credentials, supplies its own store instead. The gem ships no persistence model on
purpose: a host that already has somewhere to keep these should not be given a second
place.

Run `Hyrax::DOI.configure` inside `Rails.application.config.to_prepare`, as the generated
initializer does. Initializers run before the application's classes and this gem's can be
loaded, so naming one, such as `Hyrax::DOI::MintingPolicy`, directly in an initializer stops the
application from booting. The examples below leave that wrapper out. A class of your own, such as
the credential store below, goes under `app/` so that Rails loads and reloads it; only the
`configure` call goes in the initializer.

```ruby
class DatabaseCredentialStore < Hyrax::DOI::CredentialStore
  def fetch(provider:)
    endpoint = DataciteEndpoint.first
    Hyrax::DOI::Credentials.new(provider: provider,
                                prefix: endpoint.prefix,
                                username: endpoint.username,
                                password: endpoint.password,
                                mode: endpoint.mode)
  end
end

Hyrax::DOI.configure do |config|
  config.credential_store = DatabaseCredentialStore.new
end
```

`fetch` is called once per registration rather than cached, so credentials are read when they
are used, including inside a background job. Credentials are never passed through job
arguments, where they would be stored in the queue.

`Credentials` redacts itself in `inspect` and `to_s`, so a password cannot reach a log or
an exception report by accident.

### Describing a provider's fields

`Hyrax::DOI::CredentialStore.field_schema_for('datacite')` returns what the provider needs:
name, type, whether it is required, whether it is secret, and any fixed choices. An
admin form can render itself from this rather than hardcoding field names.

## Which work types may mint

By default, any work type that names a registrar and whose depositor asked for a DOI.
Naming a registrar is what `Hyrax::DOI::DataCiteDOIBehavior` adds, so a work type without
that concern is never eligible, whatever its metadata says.

To restrict further:

```ruby
Hyrax::DOI.configure do |config|
  config.minting_policy = Hyrax::DOI::MintingPolicy.new(work_types: %w[Dataset Monograph])
end
```

## Supplying fields DataCite requires

A registered or findable DOI needs `creators`, `titles`, `publisher`, `publicationYear`,
and a resource type. Which work field feeds which DataCite field is read from your m3
profile, so it can be changed without a deploy:

```yaml
contributor:
  datacite_mapping: creators
```

The mapping is read from the m3 profile, so it applies only with `HYRAX_FLEXIBLE=true`. With
flexible metadata off, each field is read from the work attribute of the same purpose
(`creator`, `title`, `publisher`, `date_created`, `resource_type`), or from an extractor.

Some values have to be derived rather than mapped. A repository with no `creator` field
must build creators from its typed-role contributors, which no YAML key expresses. For
those, supply an extractor:

```ruby
Hyrax::DOI.configure do |config|
  # Names, or DataCite creator hashes. A plain name is wrapped as { name: ... }.
  config.creator_extractor = lambda do |work|
    Array(work.contributor).select { |c| c.role == 'author' }.map(&:display_name)
  end

  # A single DataCite publisher, so this one returns the hash itself.
  config.publisher_extractor = ->(_work) { { name: 'My Institution' } }
end
```

Each extractor is called with the work. Return anything blank, such as `nil` or `[]`, and the
serializer falls back to reading the mapped field.

DataCite accepts only its own list of resource types. A resource type on that list is sent as
it is, matched regardless of case and spacing, so `journal article` is sent as `JournalArticle`.
Any other value is sent as `Other`, with the work's own value alongside it.

`Hyrax::DOI::DataCiteSerializer#missing_required` reports which required fields a work
still cannot supply, which is what the deposit form warns about before saving.

## Holding the DOI somewhere other than `doi`

A work type that already has an `identifier` field can keep its DOI there:

```ruby
class Monograph < Hyrax::Work
  include Hyrax::DOI::DOIBehavior
  holds_doi_in :identifier
end
```

The attribute may hold other identifiers too: `held_dois` returns only the DOIs, minting adds
to the list without removing anything, and the deposit form's DOI tab shows and replaces only
the DOIs.

Read it back with `doi_value` regardless of the attribute's name. Where the work type
already declares the attribute, from a metadata profile, a YAML schema, or its own DOI
support, that declaration wins and the gem does not redeclare it.

## Which provider mints which scheme

One default per scheme, since the provider is an institutional decision rather than a
per-work editorial one:

```ruby
Hyrax::DOI.configure do |config|
  config.default_providers = { 'doi' => 'datacite' }
end
```

## Showing the DOI on a work's page

With flexible metadata off, the page displays the fields a work type's schema describes.
`rails g hyrax:doi:add_to_work_type` adds that description. To add it by hand, put it before the
concerns, which skip a field that is already declared:

```ruby
class Monograph < Hyrax::Work
  include Hyrax::Schema(:doi) if Hyrax.config.work_include_metadata?
  include Hyrax::DOI::DOIBehavior
  include Hyrax::DOI::DataCiteDOIBehavior
end
```

The DOI fields are indexed automatically. Works saved before the gem was installed need
reindexing only if they already hold a DOI.

## Flexible metadata

Under `HYRAX_FLEXIBLE=true` the DOI fields come from your m3 profile rather than from a
work class. Add them with:

```bash
rails hyrax:doi:install_flexible_profile
```

Pass `CLASSES=Monograph,Image` to limit which classes receive them. Without it, every class
in the profile does, including `AdminSet`, `Collection`, and `FileSet`, which have no use for
them. The task writes a
**new** profile version rather than editing the current one, because saved works pin the
schema version they were created under.

The `doi` property must carry a non-empty `view:` block, or Hyrax drops it and the DOI
never renders on the show page:

```yaml
doi:
  view:
    render_as: doi
    html_dl: true
```

A profile validator warns when the property is missing, has no `view:` block, or is
available on no class the profile declares.

## Where identifiers are stored

Each identifier is a row in `hyrax_doi_persistent_identifiers`, carrying its scheme,
provider, value, the state the provider last reported, whether the gem minted it, and when
it last synced. A work's `doi` attribute is a projection of the primary row, kept so
indexing and display keep working.

Two columns matter when reading the data:

- **`state`** is the provider's own vocabulary, stored verbatim: DataCite's
  `draft`/`registered`/`findable`. It is not normalized across providers, because
  DataCite's `findable` and another agency's `public` do not mean the same thing.
- **`origin`** is `minted` or `external`. The gem only ever updates what it minted. A DOI it
  has no record of is recorded as `external` when its work is next saved, and left alone.

A DOI reserved from a form has no work yet. **`reserved_by`** is the user who reserved it, and
**`reserved_for`** is the work they were editing, if there was one. A DOI reserved while
editing can be used only by that work. One reserved on a new deposit can be used by any work
whose depositor is the user who reserved it.

DOI values are matched without regard to case, as DOIs themselves are.

Two more help when a DOI looks out of date:

- **`last_synced_at`** is when the provider last accepted an update.
- **`last_error`** is why the most recent attempt failed, and is cleared by the next success.
  A first mint that fails before DataCite creates a DOI has no row to hold this, so its reason
  is only in the log.

When saving a work triggers the update, timeouts and provider outages are retried
automatically. Rejected metadata is not: correct the work and save it again.

### DOIs minted before this table existed

A DOI minted by a 0.x version of this gem has no record, so it is treated as external and its
metadata is not updated. To have the gem manage DOIs from your own DataCite account, record
them as minted. This covers works of one type whose DOI has your prefix:

```ruby
prefix = '10.5072/'
recorder = Hyrax::DOI::IdentifierRecorder.new(scheme: 'doi', provider: 'datacite')
minted = Hyrax::DOI::PersistentIdentifier.minted.with_scheme('doi')

works = Hyrax.query_service.find_all_of_model(model: Monograph).to_a
by_doi = works.group_by { |work| work.held_dois.find { |doi| doi.start_with?(prefix) } }

by_doi.except(nil).each do |doi, holders|
  next if minted.with_value(doi).exists?
  next puts("#{doi} is on several works: #{holders.map(&:id).join(', ')}") if holders.many?

  recorder.record_minted(resource: holders.first, value: doi)
end
```

A DOI recorded this way has no status until its work is next saved, which sends its metadata
to DataCite; until then its DOI tab shows no status choices. Review any DOI it reports by hand. Whichever work a DOI is recorded for is the one whose
metadata DataCite will receive, and a findable DOI is permanent. Only include DOIs your
account owns.
