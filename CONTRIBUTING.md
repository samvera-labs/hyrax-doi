# Contributing to hyrax-doi

Technical guide to developing and testing this gem. For community guidelines, including the
code of conduct, commit conventions, and the pull request process, see
[docs/CONTRIBUTING.md](docs/CONTRIBUTING.md).

## How the test harness works

This gem has no test application of its own. It runs against Hyrax's test apps, which come
from a git submodule at `vendor/engines/hyrax`. Docker Compose mounts three directories into
the container:

| Host | Container |
|---|---|
| `vendor/engines/hyrax/.koppie` (`.dassie` for freyja) | `/app/samvera/hyrax-webapp` (the Rails app) |
| `vendor/engines/hyrax` | `/app/samvera/hyrax-engine` (Hyrax itself) |
| `.` (this repo) | `/app/samvera/hyrax-doi` (the gem) |

**Specs run from `/app/samvera/hyrax-doi`**, not from the webapp directory.

### The four test apps

As of 1.0.0 this gem is Valkyrie-only, and every configuration must pass. They differ in
metadata backend and schema mode:

| App | Valkyrie metadata | `HYRAX_FLEXIBLE` | Fedora | Wings |
|---|---|---|---|---|
| **koppie** | Postgres | `false` | no | no |
| **allinson** | Postgres | `true` | no | no |
| **sirenia** | Fedora | `false` | yes | no |
| **freyja** | Postgres (via Freyja) | `false` | yes | **yes** |

**Both flex modes are required.** This gem is platform code: `HYRAX_FLEXIBLE=false` uses the
simple YAML schema loader, `true` uses the m3 profile-driven loader, and they resolve
attributes, indexing, and show-page rendering differently. A change that works in one can
silently break the other.

**Sirenia matters** because it is the only configuration where Valkyrie resources live in
Fedora while the gem's ActiveRecord tables live in Postgres.

**Freyja matters** because it is the only configuration with Wings loaded. It runs dassie
with `VALKYRIE_TRANSITION=true`, which swaps in Hyrax's Freyja adapter: reads go through
Wings, writes come back as Valkyrie. That is the shape of an application partway through
migrating off ActiveFedora, and it is a supported configuration: **Wings may be loaded, but
works must be Valkyrie resources.** A work still persisted as an ActiveFedora object cannot
carry a Valkyrie attribute.

Allinson mounts the **same `.koppie` app directory** as koppie; it is koppie with flex
enabled, not a separate app. It has its own `Gemfile.allinson` purely so it gets its own
lockfile. Sirenia reuses `Gemfile.koppie` (it differs only in runtime configuration), which
is why there is no `Gemfile.sirenia`. Freyja mounts the `.dassie` app and uses `Gemfile.dassie`.

## Setup

Initialize the Hyrax submodule after cloning:

```
git submodule init
git submodule update
```

> **Port conflicts.** These stacks bind the same host ports as a Hyrax checkout's own
> koppie/allinson/sirenia/dassie stacks. If you have those running, stop them first
> (`docker compose -f docker-compose-koppie.yml stop` in your Hyrax checkout). The gem's
> four stacks use staggered ports and do not conflict with each other.

## Running specs

Pick a stack, bring it up, and run rspec from the gem directory:

```
docker compose -f docker-compose-koppie.yml up -d
docker compose -f docker-compose-koppie.yml exec -w /app/samvera/hyrax-doi web bash
bundle install
bundle exec rspec
```

Non-interactively, from the host:

```
docker compose -f docker-compose-koppie.yml exec -T -w /app/samvera/hyrax-doi web \
  sh -c "bundle exec rspec spec/services/hyrax/doi/datacite_client_rest_spec.rb"
```

Swap `koppie` for `allinson`, `sirenia`, or `freyja` to run the other configurations. **Run
all four before opening a pull request**, as CI does.

Each stack needs its own `bundle install` the first time, since allinson and freyja use
different Gemfiles and therefore different lockfiles.

On an Apple Silicon machine, bundler may report that `aarch64-linux` is missing from the
lockfile's platforms. Add it once per lockfile:

```
bundle lock --add-platform aarch64-linux
```

Tear down when finished:

```
docker compose -f docker-compose-koppie.yml down
```

### The `:active_fedora` tag

Specs tagged `:active_fedora` are excluded on every target, including freyja, which loads
Wings. No spec carries the tag now. **Do not add new specs with it**: new work should be
Valkyrie-native.

## Linting

```
docker compose -f docker-compose-koppie.yml exec -T -w /app/samvera/hyrax-doi web \
  sh -c "bundle exec rubocop"
```

Rubocop must pass before a pull request is merged.

It can also run on the host, which is faster for a quick check. `.ruby-version` pins Ruby 3.3
to match the container and CI; without it a version manager may select an older Ruby that
cannot load the gem's rubocop. The container remains authoritative, since it uses the bundled
rubocop version rather than whatever is installed on the host.

Note the two Ruby versions answer different questions: `.ruby-version` (3.3) is what this
project is developed and tested on, while the gemspec's `required_ruby_version` (>= 3.2) is
the minimum an adopting application needs, matching Hyrax's own floor.

## Rake tasks and generators

Hyrax's rake tasks are available under the `app` namespace (e.g. `rake app:db:migrate`).
Rails generators run normally from the gem root (e.g. `rails g job CheckDOIResolution`).

You shouldn't need to run anything from inside `vendor/engines/hyrax` unless explicitly told
to.

## Hyrax version

The submodule tracks Hyrax `main` rather than a release tag. The released `hyrax-v5.3.0`
cannot boot: its `Hyrax::Forms::ResourceForm` includes `CompoundFieldBehavior`, but the tag
does not contain the file defining that constant, so loading the form raises `NameError`.
5.3.1 and 5.3.2 comment that include out, and 5.4.0 defines the constant; none of the three
has been tested with this gem. The gemspec's floor is `hyrax >= 5.2`, for applications pinned
to a `main` commit that carried the flexible metadata stack while still reporting 5.2.0.
