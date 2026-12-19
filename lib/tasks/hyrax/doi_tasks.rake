# frozen_string_literal: true
namespace :hyrax do
  namespace :doi do
    desc 'Check the doi and doi_requested_state definitions DOI minting relies on'
    task check: :environment do
      check = Hyrax::DOI::PropertyCheck.for_current_setup

      check.errors.each { |message| puts "Error: #{message}" }
      check.warnings.each { |message| puts "Warning: #{message}" }
      puts 'No problems found.' if check.errors.empty? && check.warnings.empty?
      exit(1) if check.errors.any?
    end
  end
end
