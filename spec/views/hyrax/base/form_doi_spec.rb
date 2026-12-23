# frozen_string_literal: true
require 'rails_helper'

RSpec.describe 'hyrax/base/_form_doi', type: :view do
  let(:work) do
    Struct.new(:doi, :doi_requested_state, :doi_state, :doi_registrar, keyword_init: true) do
      def doi_value = Array(doi)
      def current_doi = Array(doi).first
    end
  end
  let(:model) { work.new(doi: [], doi_requested_state: nil, doi_state: nil, doi_registrar: 'datacite') }
  let(:form) { Hyrax::DOI::FormDouble.new(model) }
  let(:builder) { SimpleForm::FormBuilder.new('monograph', form, view, {}) }

  before do
    stub_const('Hyrax::DOI::FormDouble', Class.new(SimpleDelegator) do
      def model = __getobj__
      def model_name = ActiveModel::Name.new(nil, nil, 'Monograph')
      def to_model = self
      def persisted? = false
    end)

    allow(Flipflop).to receive(:enabled?).with(:doi_minting).and_return(true)
    view.extend(Hyrax::DOI::WorkFormHelper)
  end

  # Rack keeps the last value of a repeated scalar parameter, so the field that comes last
  # in the document wins.
  def submitted_status(html, reserved: false, choosing: nil)
    doc = Nokogiri::HTML(html)
    doc.at_css('[data-doi-reserved-intent]')&.remove_attribute('disabled') if reserved
    submitted = ->(input) { input['type'] == 'hidden' || (choosing ? input['value'] == choosing : input['checked']) }
    doc.css("input[name='monograph[doi_requested_state]']")
       .reject { |input| input['disabled'] }
       .reverse.find(&submitted)&.[]('value')
  end

  it "posts the chosen mode with the work's parameters, the only ones Hyrax gives the form" do
    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    names = Capybara.string(rendered).all('input.doi-mode__radio', visible: :all).map { |input| input['name'] }
    expect(names).to eq Array.new(3, 'monograph[doi_mode]')
  end

  it 'offers the draft button when no DOI exists yet' do
    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    expect(rendered).to have_selector('[data-doi-draft-button]')
  end

  describe 'a reserved DOI' do
    it 'is reserved for nobody in particular on a new deposit' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(Capybara.string(rendered).find('[data-doi-draft-button]')['data-doi-url']).not_to include('work_id')
    end

    it 'is reserved for the work being edited, so nobody else can use it' do
      form.define_singleton_method(:persisted?) { true }
      form.define_singleton_method(:id) { 'work-1' }
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(Capybara.string(rendered).find('[data-doi-draft-button]')['data-doi-url']).to end_with('?work_id=work-1')
    end

    it 'has somewhere of its own to appear, beside the button' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      reserved = Capybara.string(rendered).find('[data-doi-reserved]', visible: :all)
      expect(reserved).to have_selector('[data-doi-reserved-input]', visible: :all)
      expect(reserved.find(:xpath, 'ancestor::*[@class="doi-reserve"]')).to be_present
    end

    it 'stays hidden until one is reserved' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(rendered).to have_no_selector('[data-doi-reserved]')
      expect(rendered).to have_selector('[data-doi-reserved]', visible: :hidden)
    end

    it 'submits draft as the intent, so the work agrees it has a reserved DOI' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      field = Capybara.string(rendered)
                      .find('[data-doi-reserved-intent]', visible: :all)
      expect(field['value']).to eq 'draft'
      expect(field['name']).to eq 'monograph[doi_requested_state]'
    end

    it 'submits no intent until a DOI is actually reserved' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(Capybara.string(rendered).find('[data-doi-reserved-intent]', visible: :all))
        .to be_disabled
    end

    describe 'the status the form submits' do
      it 'is draft once a DOI is reserved and no status is chosen' do
        render partial: 'hyrax/base/form_doi', locals: { f: builder }

        expect(submitted_status(rendered, reserved: true)).to eq 'draft'
      end

      it 'is the status the depositor picks after reserving' do
        render partial: 'hyrax/base/form_doi', locals: { f: builder }

        expect(submitted_status(rendered, reserved: true, choosing: 'findable')).to eq 'findable'
      end

      it 'is the chosen status on a form shown again after a failed save' do
        model.doi_requested_state = 'registered'
        form.define_singleton_method(:doi_reserved) { '10.5072/reserved' }

        render partial: 'hyrax/base/form_doi', locals: { f: builder }

        expect(submitted_status(rendered)).to eq 'registered'
      end
    end

    it 'offers a copy button, since the DOI is reserved in order to be pasted elsewhere' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(rendered).to have_selector('[data-doi-copy-button]', visible: :all)
    end

    it 'submits under its own parameter, so saving keeps it' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      field = Capybara.string(rendered).find('[data-doi-reserved-input]', visible: :all)
      expect(field['name']).to eq 'monograph[doi_reserved]'
    end
  end

  describe 'choosing what to do about a DOI' do
    it 'offers the three situations as one choice' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      values = Capybara.string(rendered).all('.doi-mode__radio', visible: :all).map { |r| r['value'] }
      expect(values).to eq %w[none existing mint]
    end

    context 'for a work type with doi but no doi_requested_state' do
      let(:work) do
        Struct.new(:doi, :doi_state, :doi_registrar, keyword_init: true) do
          def doi_value = Array(doi)
          def current_doi = Array(doi).first
        end
      end
      let(:model) { work.new(doi: [], doi_state: nil, doi_registrar: 'datacite') }
      # Hyrax's work forms all have the field, since the gem adds it to their base class.
      let(:form) { Class.new(Hyrax::DOI::FormDouble) { def doi_requested_state = nil }.new(model) }

      it 'offers only recording a DOI, which is all such a work type can do' do
        render partial: 'hyrax/base/form_doi', locals: { f: builder }

        values = Capybara.string(rendered).all('.doi-mode__radio', visible: :all).map { |r| r['value'] }
        expect(values).to eq %w[none existing]
        expect(rendered).not_to include 'Reserve a DOI now'
      end
    end

    it 'preselects doing nothing' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      checked = Capybara.string(rendered)
                        .all('.doi-mode__radio', visible: :all)
                        .select { |r| r['checked'] }
                        .map { |r| r['value'] }
      expect(checked).to eq ['none']
    end

    it 'selects the minting mode for a work whose status is already chosen' do
      model.doi_requested_state = 'findable'

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      checked = Capybara.string(rendered)
                        .all('.doi-mode__radio', visible: :all)
                        .select { |r| r['checked'] }
                        .map { |r| r['value'] }
      expect(checked).to eq ['mint']
    end

    it 'selects the existing-DOI mode for a work that has one but no status' do
      model.doi = ['10.5072/abc']

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      checked = Capybara.string(rendered)
                        .all('.doi-mode__radio', visible: :all)
                        .select { |r| r['checked'] }
                        .map { |r| r['value'] }
      expect(checked).to eq ['existing']
    end

    it 'clears the status unless a status radio is checked' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(submitted_status(rendered)).to eq ''
      expect(submitted_status(rendered, choosing: 'registered')).to eq 'registered'
    end

    it 'says what each status does, and whether it can be undone' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      page = Capybara.string(rendered)
      { 'draft' => 'reversible', 'registered' => 'permanent', 'findable' => 'permanent' }.each do |state, badge|
        label = page.find("label[for='monograph_doi_requested_state_#{state}']", visible: :all)
        expect(label).to have_text(I18n.t("hyrax.doi.form.status.help.#{state}").squish, normalize_ws: true)
        expect(label).to have_text(I18n.t("hyrax.doi.form.status.badges.#{badge}"))
      end
    end

    # The stylesheet drives the disclosure, so the tab must not depend on the host having
    # required the gem's JavaScript.
    it 'brings its own stylesheet' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(rendered).to have_selector("link[href*='doi_form']", visible: :all)
    end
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

    it 'points at the path the host actually mounted' do
      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      url = Capybara.string(rendered).find('[data-doi-autofill-button]')['data-doi-url']
      expect(url).to eq view.hyrax_doi.autofill_path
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

  it 'offers the three states a DOI can be minted into' do
    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    values = Capybara.string(rendered)
                     .all('[data-doi-status-radio]', visible: :all)
                     .map { |radio| radio['value'] }
    expect(values).to eq %w[draft registered findable]
  end

  it 'closes off the modes that would take away a registered DOI' do
    model.doi_state = 'findable'

    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    page = Capybara.string(rendered)
    expect(page.find('#doi_mode_none', visible: :all)).to be_disabled
    expect(page.find('#doi_mode_existing', visible: :all)).to be_disabled
    expect(page.find('#doi_mode_mint', visible: :all)).not_to be_disabled
  end

  describe 'a work that already holds a DOI' do
    it 'is not offered minting when the DOI came from elsewhere' do
      model.doi = ['10.5072/abc']

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(rendered).to have_no_selector('#doi_mode_mint')
      expect(rendered).to have_no_selector('[data-doi-status-radio]')
      expect(rendered).to have_no_text(I18n.t('hyrax.doi.form.modes.mint.title'))
    end

    it 'keeps showing a DOI from elsewhere when an old status is still stored' do
      model.doi = ['10.5072/abc']
      model.doi_requested_state = 'findable'

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      checked = Capybara.string(rendered).all('.doi-mode__radio', visible: :all).select { |r| r['checked'] }
      expect(checked.map { |r| r['value'] }).to eq ['existing']
    end

    it 'still offers minting on a new deposit shown again with a DOI typed into it' do
      form.define_singleton_method(:doi) { ['10.5072/typed'] }

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(rendered).to have_selector('#doi_mode_mint', visible: :all)
    end

    it 'offers its status, without offering to mint, when this repository minted it' do
      model.doi = ['10.5072/abc']
      model.doi_state = 'registered'

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(rendered).to have_selector('[data-doi-status-radio]', visible: :all)
      expect(rendered).to have_no_text(I18n.t('hyrax.doi.form.modes.mint.title'))
      expect(rendered).to have_text(I18n.t('hyrax.doi.form.modes.minted.title'))
    end
  end

  describe 'replacing a reserved DOI' do
    let(:input) { Capybara.string(rendered).find('[data-doi-input]', visible: :all) }

    it 'warns before the reserved DOI a work holds is replaced' do
      model.doi = ['10.5072/abc']
      model.doi_state = 'draft'

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(input['data-doi-reserved-draft']).to eq '10.5072/abc'
      expect(Capybara.string(rendered).find('[data-doi-tab]')['data-doi-replace-reserved-warning'])
        .to eq I18n.t('hyrax.doi.form.existing.replace_reserved_confirm')
    end

    it 'names the stored DOI when the form is shown again with another one typed in' do
      model.doi = ['10.5072/abc']
      model.doi_state = 'draft'
      form.define_singleton_method(:doi) { ['10.1038/typed'] }

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(input['data-doi-reserved-draft']).to eq '10.5072/abc'
    end

    it 'does not warn when the shown DOI is not the reserved one' do
      model.doi = ['10.1038/elsewhere', '10.5072/abc']
      model.doi_state = 'draft'
      model.define_singleton_method(:current_doi) { '10.5072/abc' }

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(input['data-doi-reserved-draft']).to be_nil
    end

    it 'does not warn about a DOI past draft, which cannot be replaced' do
      model.doi = ['10.5072/abc']
      model.doi_state = 'findable'

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(input['data-doi-reserved-draft']).to be_nil
    end

    it 'does not warn about a DOI from elsewhere' do
      model.doi = ['10.5072/abc']

      render partial: 'hyrax/base/form_doi', locals: { f: builder }

      expect(input['data-doi-reserved-draft']).to be_nil
    end
  end

  it 'closes off intents DataCite can no longer reach' do
    model.doi_state = 'findable'

    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    page = Capybara.string(rendered)
    expect(page.find('#monograph_doi_requested_state_draft', visible: :all)).to be_disabled
    expect(page.find('#monograph_doi_requested_state_registered', visible: :all)).not_to be_disabled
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

  it 'does not mention minting on a work type the repository excluded' do
    Hyrax::DOI.config.minting_policy = Hyrax::DOI::MintingPolicy.new(work_types: %w[Dataset])

    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    expect(Capybara.string(rendered).text).not_to match(/mint/i)
    expect(rendered).to have_text(I18n.t('hyrax.doi.form.record_only.intro'))
  end

  it 'does not mention minting when the feature is off' do
    allow(Flipflop).to receive(:enabled?).with(:doi_minting).and_return(false)

    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    expect(Capybara.string(rendered).text).not_to match(/mint/i)
  end

  it 'offers only an existing DOI on a work type with nothing to mint through' do
    model.doi_registrar = nil

    render partial: 'hyrax/base/form_doi', locals: { f: builder }

    expect(rendered).to have_no_selector('#doi_mode_mint')
    expect(rendered).to have_no_selector('[data-doi-draft-button]')
  end
end
