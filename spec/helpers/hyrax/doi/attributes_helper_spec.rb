# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::AttributesHelper, type: :helper do
  let(:options) { { render_as: 'doi', html_dl: true }.with_indifferent_access }

  def presenter_for(state)
    document = SolrDocument.new('id' => 'work-1', 'doi_ssim' => ['10.5072/abc'], 'doi_state_ssi' => state)
    Hyrax::WorkShowPresenter.new(document, nil)
  end

  it 'leaves a draft DOI off the show page, since its link would be dead' do
    expect(helper.field_visible?(options, presenter_for('draft'))).to be false
  end

  ['registered', 'findable', nil].each do |state|
    it "shows a DOI whose state is #{state.inspect}" do
      expect(helper.field_visible?(options, presenter_for(state))).to be true
    end
  end

  it 'shows the other fields of a work whose DOI is a draft' do
    expect(helper.field_visible?({ html_dl: true }, presenter_for('draft'))).to be true
  end

  it 'still honors the rules Hyrax applies' do
    expect(helper.field_visible?(options.merge(show_page: false), presenter_for('findable'))).to be false
  end
end
