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

  it 'renders nothing for a blank value' do
    expect(described_class.new(:doi, [], {}).render).to be_blank
  end
end
