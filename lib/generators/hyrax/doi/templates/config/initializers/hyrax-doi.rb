# frozen_string_literal: true
# The gem wires itself into works, forms, SolrDocument, presenters, helpers, and routes,
# so nothing here is required to make DOIs work. Credentials come from DATACITE_PREFIX,
# DATACITE_USERNAME, DATACITE_PASSWORD, and DATACITE_MODE by default.
#
# Everything below is optional, apart from the host if the application sets none.

## The host for the URL registered with each DOI. DOIs are registered from a background
## job, which has no request to take a host from, so set one here unless the application
## already does.
# Rails.application.routes.default_url_options[:host] = 'localhost:3000'

# In to_prepare because initializers run before the application's classes, and this
# gem's, can be loaded: naming one here directly stops the application from booting.
Rails.application.config.to_prepare do
  Hyrax::DOI.configure do |config|
    ## Where credentials are read from. The default reads the environment variables above;
    ## replace it to read from a database record, Rails credentials, or a secret store.
    # config.credential_store = MyCredentialStore.new

    ## Which work types may mint. Defaults to any work type with doi and doi_requested_state
    ## whose depositor asked for a DOI.
    # config.minting_policy = Hyrax::DOI::MintingPolicy.new(work_types: %w[Dataset Monograph])

    ## Builds DataCite's `creators` for a repository whose works have no creator field.
    ## Return names, or DataCite creator hashes.
    # config.creator_extractor = ->(work) { Array(work.contributor) }
  end
end
