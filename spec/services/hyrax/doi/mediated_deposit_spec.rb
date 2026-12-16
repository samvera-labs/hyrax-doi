# frozen_string_literal: true
require 'rails_helper'

RSpec.describe 'depositing a work that needs approval' do
  let(:user) { create(:user) }
  let(:work) { Hyrax.persister.save(resource: DOIWork.new(title: ['In review'], depositor: user.user_key)) }
  let(:registrar) do
    Hyrax::DOI::DataCiteRegistrar.new(credentials: Hyrax::DOI::Credentials.new(
      provider: 'datacite', prefix: '10.5072', username: 'u', password: 'p', mode: 'test'
    ))
  end
  let(:workflow) { Sipity::Workflow.create!(name: 'mediated', active: true, permission_template: create(:permission_template)) }

  def action(name, to:, methods:)
    state = workflow.workflow_states.find_or_create_by!(name: to)
    Sipity::WorkflowAction.create!(workflow:, name:, resulting_workflow_state: state).tap do |created|
      methods.each_with_index { |service, weight| created.triggered_methods.create!(service_name: service, weight:) }
    end
  end

  def run(action)
    Hyrax::Workflow::WorkflowActionService.run(
      subject: Hyrax::WorkflowActionInfo.new(Hyrax.query_service.find_by(id: work.id), user), action:
    )
  end

  before do
    work.permission_manager.read_groups = ['public']
    work.permission_manager.acl.save
    Sipity::Entity.create!(proxy_for_global_id: Hyrax::GlobalID(work).to_s, workflow:, workflow_state: nil)
    allow(Hyrax::DOI::PersistentIdentifier).to receive(:primary_for)
      .and_return(Hyrax::DOI::PersistentIdentifier.new(origin: 'minted'))
  end

  def open_at_each_sync
    seen = []
    allow(Hyrax::DOI::SyncDOIJob).to receive(:perform_later) do |id|
      seen << registrar.send(:open?, Hyrax.query_service.find_by(id:))
    end
    yield
    seen
  end

  it 'is never treated as open on its way into review, and is once approved' do
    deposit = action('deposit', to: 'pending_review',
                                methods: %w[Hyrax::Workflow::GrantReadToDepositor Hyrax::Workflow::DeactivateObject])
    approve = action('approve', to: 'deposited',
                                methods: %w[Hyrax::Workflow::GrantReadToDepositor Hyrax::Workflow::ActivateObject])

    entering = open_at_each_sync { run(deposit) }
    expect(entering).not_to be_empty
    expect(entering).to all(be false)

    expect(open_at_each_sync { run(approve) }.last).to be true
  end
end
