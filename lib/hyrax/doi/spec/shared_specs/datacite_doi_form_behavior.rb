# frozen_string_literal: true
RSpec.shared_examples "a DataCite DOI-enabled form" do
  subject { form }

  it 'reads the minting intent its work holds' do
    work = form.model
    work.doi_requested_state = 'findable'

    expect(form.class.new(work).doi_requested_state).to eq 'findable'
  end

  it 'accepts an intent and writes it back to the work' do
    form.validate('doi_requested_state' => 'registered')
    form.sync

    expect(form.model.doi_requested_state).to eq 'registered'
  end

  it 'returns the resource from sync, having set the intent' do
    form.validate('doi_requested_state' => 'registered')

    expect(form.sync).to be_a(Valkyrie::Resource).and have_attributes(doi_requested_state: 'registered')
  end
end
