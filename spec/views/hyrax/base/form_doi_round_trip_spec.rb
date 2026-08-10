# frozen_string_literal: true
require 'rails_helper'

# Renders the DOI tab, posts back exactly what a browser would, and validates a new form with
# only the work's own parameters, which is all Hyrax passes it.
RSpec.describe 'submitting the DOI tab', type: :view do
  let(:form_class) do
    Class.new(Hyrax::Forms::ResourceForm(DOIWork)) do
      include Hyrax::DOI::DOIFormBehavior
      include Hyrax::DOI::DataCiteDOIFormBehavior
    end
  end
  let(:work) { DOIWork.new(title: ['Moomin']) }
  let(:form) { form_class.new(work) }
  let(:param_key) { form.model_name.param_key }
  let(:minting) { true }

  before do
    allow(Flipflop).to receive(:enabled?).and_call_original
    allow(Flipflop).to receive(:enabled?).with(:doi_minting).and_return(minting)
    view.extend(Hyrax::DOI::WorkFormHelper)
  end

  # Disabled inputs and unchecked radios are not submitted; a radio the depositor picks
  # replaces the checked one in its group, unless it is disabled.
  def resubmit(choose: {})
    render partial: 'hyrax/base/form_doi', locals: { f: SimpleForm::FormBuilder.new(param_key, form, view, {}) }
    inputs = Capybara.string(rendered).all('input', visible: :all).reject { |input| input[:disabled] }
    params = Rack::Utils.parse_nested_query(URI.encode_www_form(submitted(inputs, choose)))
    form_class.new(work).tap { |fresh| fresh.validate(params.fetch(param_key)) }
  end

  def submitted(inputs, choose)
    chosen = choose.select { |name, value| inputs.any? { |i| i[:type] == 'radio' && i[:name] == name && i[:value] == value } }
    inputs.filter_map do |input|
      next [input[:name], input[:value].to_s] unless input[:type] == 'radio'
      next [input[:name], input[:value]] if checked?(input, chosen)
    end
  end

  def checked?(radio, chosen)
    chosen.key?(radio[:name]) ? chosen[radio[:name]] == radio[:value] : radio[:checked].present?
  end

  describe 'a work whose DOI has been registered' do
    let(:work) do
      DOIWork.new(title: ['Moomin'], doi: ['10.5072/abc'], doi_status_when_public: 'findable')
             .tap { |w| w.define_singleton_method(:doi_state) { 'findable' } }
    end

    it 'keeps asking for a findable DOI when the depositor picks no DOI' do
      expect(resubmit(choose: { "#{param_key}[doi_mode]" => 'none' }).doi_status_when_public).to eq 'findable'
    end

    it 'keeps asking for a findable DOI when the depositor picks an existing DOI' do
      expect(resubmit(choose: { "#{param_key}[doi_mode]" => 'existing' }).doi_status_when_public).to eq 'findable'
    end
  end

  describe 'with minting switched off' do
    let(:minting) { false }
    let(:work) { DOIWork.new(title: ['Moomin'], doi: ['10.5072/abc'], doi_status_when_public: 'findable') }

    it 'keeps the status the work already asked for' do
      expect(resubmit.doi_status_when_public).to eq 'findable'
    end
  end

  describe 'a reserved DOI on a form shown again after a failed save' do
    before do
      form.validate('doi_mode' => 'mint', 'doi_reserved' => '10.5072/reserved',
                    'doi' => [''], 'doi_status_when_public' => 'draft')
    end

    it 'is submitted again rather than lost' do
      expect(Array(resubmit.doi)).to eq ['10.5072/reserved']
    end
  end
end
