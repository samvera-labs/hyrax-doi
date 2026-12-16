# frozen_string_literal: true
require 'rails_helper'

RSpec.describe 'depositing on behalf of someone else with a reserved DOI' do
  let(:proxy) { create(:user) }
  let(:owner) { create(:user) }

  before do
    allow(Hyrax::DOI::SyncDOIJob).to receive(:perform_later)
    Hyrax::AdminSetCreateService.find_or_create_default_admin_set
    Hyrax::DOI::IdentifierRecorder.new(scheme: 'doi', provider: 'datacite')
                                  .record_reservation(value: '10.5072/reserved', reserved_by: proxy.user_key)
  end

  it 'gives the work the DOI its proxy reserved, though it ends up with another depositor' do
    change_set = Hyrax::ChangeSet.for(DOIWork.new)
    change_set.title = ['By proxy']
    change_set.doi = ['10.5072/reserved']

    work = Hyrax::Transactions::Container['change_set.create_work']
           .with_step_args('change_set.set_user_as_depositor' => { user: proxy },
                           'work_resource.change_depositor' => { user: owner })
           .call(change_set).value!

    expect(work.depositor).to eq owner.user_key
    expect(work.doi_record).to have_attributes(value: '10.5072/reserved', resource_id: work.id.to_s)
  end
end
