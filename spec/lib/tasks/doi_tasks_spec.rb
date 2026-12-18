# frozen_string_literal: true
require 'rails_helper'
require 'rake'

RSpec.describe 'rake hyrax:doi:check' do
  subject(:task) { Rake::Task['hyrax:doi:check'] }

  around do |example|
    original = Rake.application
    Rake.application = Rake::Application.new
    Rake::Task.define_task(:environment)
    load Hyrax::DOI::Engine.root.join('lib', 'tasks', 'hyrax', 'doi_tasks.rake').to_s
    example.run
  ensure
    Rake.application = original
  end

  before do
    allow(Hyrax::DOI::PropertyCheck).to receive(:for_current_setup)
      .and_return(instance_double(Hyrax::DOI::PropertyCheck, errors:, warnings: ['a warning']))
  end

  context 'with only warnings' do
    let(:errors) { [] }

    it 'prints them and succeeds' do
      expect { task.invoke }.to output(/Warning: a warning/).to_stdout
    end
  end

  context 'with an error' do
    let(:errors) { ['an error'] }

    it 'prints it and fails' do
      expect do
        expect { task.invoke }.to raise_error(SystemExit) { |error| expect(error.status).to eq 1 }
      end.to output(/Error: an error/).to_stdout
    end
  end
end
