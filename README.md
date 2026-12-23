# Hyrax::DOI
Code: [![Lint and Test](https://github.com/samvera-labs/hyrax-doi/actions/workflows/lint-test.yml/badge.svg)](https://github.com/samvera-labs/hyrax-doi/actions/workflows/lint-test.yml)
[![Code Climate](https://codeclimate.com/github/samvera-labs/hyrax-doi/badges/gpa.svg)](https://codeclimate.com/github/samvera-labs/hyrax-doi)


Docs: [![Contribution Guidelines](http://img.shields.io/badge/CONTRIBUTING-Guidelines-blue.svg)](./CONTRIBUTING.md)
[![Apache 2.0 License](http://img.shields.io/badge/APACHE2-license-blue.svg)](./LICENSE)

Jump in: [![Slack Status](http://slack.samvera.org/badge.svg)](http://slack.samvera.org/)

Hyrax-doi mints DOIs for works in a Hyrax application, keeps the provider's copy of their
metadata current, and fills a deposit form from a DOI someone else has already minted.

## Features

### Minting is always something a person asks for

A DOI is never created as a side effect of saving a work. There are two ways to ask:

- **Choose a status on the deposit form.** *Do not mint* is the default; *Draft*,
  *Registered*, and *Findable* each mint when the work is saved.
- **Press "Reserve a DOI now" on the deposit form**, under *Mint a new DOI for this work*.
  This reserves a draft DOI before the work is saved, so it can be written into the files
  being uploaded.

A work deposited without a DOI gets one the same way: edit it, choose a status, and save.

**Updates are automatic, but only for works that already have a DOI.** Editing such a work
pushes its new metadata to the provider. Editing a work without one mints nothing unless a
status is chosen.

### Intent and state are separate

The status chosen on the form is the depositor's *intent*. What the provider currently
reports is recorded separately, and the two legitimately differ:

- **While a work is private or embargoed**, a work marked *findable* is `registered`: its DOI
  resolves but is not publicly indexed. It becomes findable when the work becomes public,
  including when an embargo expires.
- **While a work awaits approval**, its DOI stays a `draft`. Registering is permanent, and a
  rejected submission would leave a DOI that can never be deleted. Approval moves it forward.

A findable DOI becomes `registered` if its work stops being public, or goes back for review.

All of this depends on the `doi_minting` feature flag. While it is off, nothing is sent to the
provider at all: no new DOIs, no metadata updates, and no state changes. Changes made in the
meantime reach the provider the next time each work is saved with the flag on.

A draft DOI is reserved but does not resolve, so the DOI field is left off the work's page.

### Autofill from an existing DOI

A depositor cataloging something published elsewhere can paste its DOI and fill the form
from the metadata its publisher registered. This reads metadata and mints nothing.

When the work is saved, a DOI this gem did not mint is recorded as external. Its metadata is
never sent to the provider.

Metadata is read from doi.org by content negotiation, so **any registration agency
resolves**: CrossRef, DataCite, JaLC, and the rest.

### More than one identifier per work

Identifiers are stored in their own table, one row per identifier, each with its own state
and sync history. A work can hold a DOI and another identifier at the same time without
either overwriting the other.

## Compatibility

Requires the **flexible metadata stack** and is **Valkyrie-only**. The gem supports both
`HYRAX_FLEXIBLE=false` and `HYRAX_FLEXIBLE=true`.

The suite runs against a commit of Hyrax's `main` branch (see [CONTRIBUTING.md](CONTRIBUTING.md)).
Hyrax 5.3.0 cannot boot, because it includes a form module it does not define. This gem has
not been tested against 5.3.1, 5.3.2 or 5.4.0.

The declared floor is `hyrax >= 5.3`. An application pinned to a Hyrax `main` commit that still
reported 5.2.0 needs to move to a later one.

ActiveFedora is not supported as of 1.0.0; use the `0.3-stable` branch for those
applications. An application migrating to Valkyrie is supported, provided its works are
Valkyrie resources.

Tested against Hyrax's own test applications in four configurations (koppie, allinson,
sirenia, and freyja), covering both flex modes, both Postgres and Fedora metadata
backends, and an application with Wings loaded. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Installation

Add the gem:

```ruby
gem 'hyrax-doi'
```

Then:

```bash
bundle install
rails g hyrax:doi:install
rails db:migrate
```

The generator adds an initializer, whose settings are all optional, and the migration for the
table identifiers are recorded in. The gem wires itself into Hyrax's works, deposit forms,
indexing, work page presenter, `SolrDocument`, and routes, and mounts its routes at `/doi`.
A reader your `SolrDocument` already defines for one of the DOI fields is kept.

Its routes are added after your own. If your routes end in a catch-all route, mount the
engine above it; the gem then keeps your mount and adds none of its own:

```ruby
# config/routes.rb
mount Hyrax::DOI::Engine, at: '/doi', as: 'hyrax_doi'
```

The mount point is yours to choose, but it must be named `hyrax_doi`.

Set your DataCite credentials in the environment:

```bash
DATACITE_PREFIX=10.5072
DATACITE_USERNAME=...
DATACITE_PASSWORD=...
DATACITE_MODE=test        # or production; defaults to test
```

DataCite is contacted only while the `doi_minting` feature flag is on. It is on by default and
can be switched off from the Hyrax admin dashboard.

If your application does not already set `host` in `default_url_options`, set it: the URL
registered with each DOI is built from it.

### Giving a work type DOIs

A work type has DOIs when it has a `doi` property, and can mint them when it also has a
`doi_requested_state` property, which holds the status the depositor chose. You define both;
the gem reads them but declares neither. A work type without `doi` gets no DOI tab, and
saving it does nothing DOI-related.
The gem recognizes the property by its name alone, so a `doi` attribute that another gem or
your application adds to a work type for some other purpose is treated as this one.

With flexible metadata on (`HYRAX_FLEXIBLE=true`), add both properties to your m3 profile and
list your work types under each `available_on`:

```yaml
properties:
  doi:
    available_on:
      class:
        - Monograph
    cardinality:
      minimum: 0
    data_type: array
    display_label:
      default: DOI
    indexing:
      - doi_ssim
      - doi_tesim
    form:
      primary: false
      display: false
    property_uri: http://purl.org/ontology/bibo/doi
    range: http://www.w3.org/2001/XMLSchema#string
    view:
      render_as: doi
      html_dl: true
  doi_requested_state:
    available_on:
      class:
        - Monograph
    cardinality:
      minimum: 0
      maximum: 1
    data_type: string
    display_label:
      default: DOI requested state
    indexing:
      - doi_requested_state_ssi
    form:
      primary: false
      display: false
    property_uri: http://samvera.org/ns/hyrax/doi#doi_requested_state
    range: http://www.w3.org/2001/XMLSchema#string
```

Both are hidden from Hyrax's generic form fields because the DOI tab renders them itself.
`render_as: doi` hides a draft DOI on the work's page, where it would be a link that does not
resolve. `doi_requested_state` must hold a single value.

With flexible metadata off, include the schema the gem ships, which defines both properties
the same way, in each work type that should have DOIs:

```ruby
class Monograph < Hyrax::Work
  include Hyrax::Schema(:doi)
end
```

To define them yourself instead, copy the attributes from the gem's
[`config/metadata/doi.yaml`](config/metadata/doi.yaml) into your own schema file.

### Checking the definitions

Saving an m3 profile runs the gem's validator. It refuses a profile where
`doi_requested_state` can hold several values, or where another property is indexed to a
Solr field the gem writes, which would overwrite the gem's values. It warns, without
refusing, when no work type has `doi`, when `doi` is not displayed with `render_as: doi`, or
when a work type has `doi` but not `doi_requested_state`.

With flexible metadata off, run the same checks against your work types:

```bash
rails hyrax:doi:check
```

It exits with a non-zero status when it finds an error.

## Configuration

Everything above works with no other configuration. For credentials kept somewhere other than
the environment, restricting which work types may mint, or deriving DataCite's required fields
from your own metadata, see [docs/CONFIGURATION.md](docs/CONFIGURATION.md).

## Development

See [CONTRIBUTING.md](CONTRIBUTING.md) for setting up a development environment, running
specs against the four test apps, and linting.

For community guidelines, including the code of conduct, commit conventions, and the pull
request process, see [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md).
