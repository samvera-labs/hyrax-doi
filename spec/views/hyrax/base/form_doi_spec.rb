# frozen_string_literal: true
require 'rails_helper'

RSpec.describe 'hyrax/base/_form_doi', type: :view do
  let(:work) { Struct.new(:doi, :doi_status_when_public, :doi_state, :doi_registrar, keyword_init: true) }
  let(:model) { work.new(doi: [], doi_status_when_public: nil, doi_state: nil, doi_registrar: 'datacite') }
  let(:form) { Hyrax::DOI::FormDouble.new(model) }
  # SimpleForm's builder, not Rails': the partial calls f.input, which only it provides.
  let(:builder) { SimpleForm::FormBuilder.new('monograph', form, view, {}) }

  before do
    stub_const('Hyrax::DOI::FormDouble', Class.new(SimpleDelegator) do
      def model = __getobj__
      def model_name = ActiveModel::Name.new(nil, nil, 'Monograph')
      def model_class = self.class
      def self.human_attribute_name(field) = field.to_s.titleize
      def to_model = self
      def persisted? = false
    end)

    allow(Flipflop).to receive(:enabled?).with(:doi_minting).and_return(true)
    view.extend(Hyrax::DOI::WorkFormHelper)
  end

  it 'offers the draft button when no DOI exists yet' do
    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    expect(rendered).to have_selector('[data-doi-draft-button]')
  end

  it 'withholds the draft button once the work has a DOI' do
    model.doi = ['10.5072/abc']

    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    expect(rendered).to have_no_selector('[data-doi-draft-button]')
  end

  describe 'the autofill button' do
    it 'is offered even when a DOI is already present, since the work may be published elsewhere' do
      model.doi = ['10.5072/abc']

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(rendered).to have_selector('[data-doi-autofill-button]')
    end

    # The JS derives each field's wrapper selector from this, so a wrong param key would
    # silently fill nothing.
    it 'carries the param key the JS needs to find form fields' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(Capybara.string(rendered).find('[data-doi-autofill-button]')['data-doi-param-key'])
        .to eq 'monograph'
    end

    it 'carries a confirmation, since autofill overwrites what the depositor typed' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(Capybara.string(rendered).find('[data-doi-autofill-button]')['data-doi-confirm'])
        .to be_present
    end
  end

  it 'renders every intent, blank first' do
    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    values = Capybara.string(rendered)
                     .all('[data-doi-status-radio]')
                     .map { |radio| radio['value'] }
    expect(values).to eq ['', 'draft', 'registered', 'findable']
  end

  it 'closes off intents DataCite can no longer reach' do
    model.doi_state = 'findable'

    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    page = Capybara.string(rendered)
    expect(page.find('#monograph_doi_status_when_public_none')).to be_disabled
    expect(page.find('#monograph_doi_status_when_public_draft')).to be_disabled
    expect(page.find('#monograph_doi_status_when_public_registered')).not_to be_disabled
  end

  it 'hides the minting controls when the feature is off' do
    allow(Flipflop).to receive(:enabled?).with(:doi_minting).and_return(false)

    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    expect(rendered).to have_no_selector('[data-doi-draft-button]')
    expect(rendered).to have_no_selector('[data-doi-status-radio]')
  end

  it 'offers only an existing DOI on a work type the repository excluded from minting' do
    Hyrax::DOI.config.minting_policy = Hyrax::DOI::MintingPolicy.new(work_types: %w[Dataset])

    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    expect(rendered).to have_no_selector('#doi_mode_mint')
    expect(rendered).to have_no_selector('[data-doi-draft-button]')
    expect(rendered).to have_no_selector('[data-doi-status-radio]')
    expect(rendered).to have_selector('#doi_mode_existing')
  end

  it 'offers only an existing DOI on a work type with nothing to mint through' do
    model.doi_registrar = nil

    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    expect(rendered).to have_no_selector('#doi_mode_mint')
    expect(rendered).to have_no_selector('[data-doi-draft-button]')
  end
end
