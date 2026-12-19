# frozen_string_literal: true
require 'rails_helper'
# Generators are not automatically loaded by Rails
require 'generators/hyrax/doi/migrations_generator'

RSpec.describe Hyrax::DOI::MigrationsGenerator, type: :generator do
  destination Hyrax::DOI::Engine.root.join('tmp', 'generator_testing')

  before { prepare_destination }

  def migration
    Dir.glob(File.join(destination_root, 'db/migrate/*create_hyrax_doi_persistent_identifiers.rb')).first
  end

  it 'writes the migration' do
    run_generator

    expect(migration).to be_present
  end

  # The template interpolates migration_version, which Rails does not supply to a plain
  # generator -- without it the generator raises NameError instead of writing anything.
  it 'stamps the Rails version the migration inherits from' do
    run_generator

    expect(File.read(migration))
      .to match(/class CreateHyraxDOIPersistentIdentifiers < ActiveRecord::Migration\[\d+\.\d+\]/)
  end

  # Rails loads a migration by camelizing its filename, and the engine's DOI acronym makes
  # that CreateHyraxDOIPersistentIdentifiers. Any other spelling raises NameError on
  # db:migrate rather than at generate time.
  it 'names the class what Rails will look for' do
    run_generator

    expect(File.read(migration))
      .to include('class CreateHyraxDOIPersistentIdentifiers')
    expect(File.basename(migration).camelize).to include('CreateHyraxDOIPersistentIdentifiers')
  end

  it 'creates the table the gem records identifiers in' do
    run_generator

    body = File.read(migration)
    expect(body).to include('create_table :hyrax_doi_persistent_identifiers')
    %w[resource_id reserved_by reserved_for scheme provider value state origin primary].each do |column|
      expect(body).to match(/^\s*t\.\w+ :#{column}\b/)
    end
  end

  it 'indexes the lookup the gem does on every save' do
    run_generator

    expect(File.read(migration)).to match(/add_index :hyrax_doi_persistent_identifiers,\s*%i\[resource_id scheme\]/)
  end
end
