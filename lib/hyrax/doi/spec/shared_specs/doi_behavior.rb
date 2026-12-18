# frozen_string_literal: true

# Include this in an application's own spec for a work type that mints DOIs, to check the
# type is wired the way the registrar expects:
#
#   RSpec.describe Monograph do
#     let(:work) { described_class.new }
#     it_behaves_like 'a DOI-enabled model'
#   end
RSpec.shared_examples "a DOI-enabled model" do
  subject { work }

  it 'defines doi and doi_requested_state' do
    expect(subject).to respond_to(:doi, :doi=, :doi_requested_state, :doi_requested_state=)
  end

  it 'stores a DOI in doi, and reads it back through doi_value' do
    subject.doi_value = ['10.5072/shared-example']

    expect(Array(subject.doi)).to eq ['10.5072/shared-example']
    expect(subject.doi_value).to eq ['10.5072/shared-example']
  end

  # Naming a registrar Hyrax knows is what makes a work type mintable: the minting policy
  # treats a work with none as ineligible, whatever its metadata says.
  it 'names a registrar Hyrax knows' do
    expect(Hyrax.config.identifier_registrars).to have_key(subject.doi_registrar.to_s.to_sym)
  end
end
