# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::Renderers::DOIAttributeRenderer do
  let(:values) { ['10.5072/abc123'] }

  def render(vals = values, options = {})
    Capybara.string(described_class.new(:doi, vals, options).render)
  end

  # The one example that catches a rename breaking the constant lookup.
  it 'is what Hyrax resolves render_as: doi to' do
    presenter = Class.new { include Hyrax::PresentsAttributes }.new

    expect(presenter.send(:find_renderer_class, :doi)).to eq described_class
  end

  it 'links the DOI to its resolver rather than showing a bare string' do
    expect(render).to have_link '10.5072/abc123', href: 'https://doi.org/10.5072/abc123'
  end

  # A DOI arriving from autofill may already carry the resolver prefix, and doubling it
  # would produce a link that does not resolve.
  it 'does not double a prefix that is already there' do
    expect(render(['https://doi.org/10.5072/abc123']))
      .to have_link '10.5072/abc123', href: 'https://doi.org/10.5072/abc123'
  end

  it 'links each form of DOI it recognizes to the same resolver URL' do
    page = render(['doi:10.5072/abc123', 'https://www.doi.org/10.5072/def456'])

    expect(page).to have_link '10.5072/abc123', href: 'https://doi.org/10.5072/abc123'
    expect(page).to have_link '10.5072/def456', href: 'https://doi.org/10.5072/def456'
  end

  it 'encodes characters that would otherwise end the resolver path' do
    expect(render(['10.5072/a#b?c%d/e']))
      .to have_link '10.5072/a#b?c%d/e', href: 'https://doi.org/10.5072/a%23b%3Fc%25d/e'
  end

  it 'encodes the slashes of a DOI with a . or .. segment, which a browser would otherwise resolve away' do
    expect(render(['10.5072/a/../b', '10.5072/./c']))
      .to have_link('10.5072/a/../b', href: 'https://doi.org/10.5072%2Fa%2F..%2Fb')
      .and have_link('10.5072/./c', href: 'https://doi.org/10.5072%2F.%2Fc')
  end

  it 'does not encode a resolver link a second time' do
    expect(render(['https://doi.org/10.5072/a%23b']))
      .to have_link '10.5072/a#b', href: 'https://doi.org/10.5072/a%23b'
  end

  it 'shows a value that is not a DOI as text rather than a broken link' do
    page = render(['not a doi'])

    expect(page).to have_text 'not a doi'
    expect(page).to have_no_link
  end

  it 'shows a resolver link that is not a DOI as text rather than a broken link' do
    page = render(['https://doi.org/not-a-doi'])

    expect(page).to have_text 'https://doi.org/not-a-doi'
    expect(page).to have_no_link
  end

  it 'renders nothing for a blank value' do
    expect(described_class.new(:doi, [], {}).render).to be_blank
  end
end
