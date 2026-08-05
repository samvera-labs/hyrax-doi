# frozen_string_literal: true
Hyrax::DOI::Engine.routes.draw do
  # POST, not GET: it reserves a real identifier at DataCite, so it must not be reachable by
  # a speculative request from a browser or a link prefetcher.
  post '/create_draft_doi', controller: 'hyrax_doi', action: 'create_draft_doi', as: 'create_draft_doi'

  get '/autofill', controller: 'hyrax_doi', action: 'autofill', as: 'autofill'
end
