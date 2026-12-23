# frozen_string_literal: true
require 'rails/generators'

module Hyrax
  module DOI
    class InstallGenerator < Rails::Generators::Base
      source_root File.expand_path('../templates', __FILE__)

      # Required due to non-standard capitalization of DOI namespace
      namespace 'hyrax:doi:install'
      # Same as adding --skip-namespace flag to generator call
      # This removes the hyrax/doi namespace from class_path
      # Namespaces passed as the argument will still appear in class_path
      class_option :skip_namespace, default: true

      def generate_config
        copy_file 'config/initializers/hyrax-doi.rb', app_path('config', 'initializers', 'hyrax-doi.rb')
      end

      # Every identifier the gem records lives in this table, so minting raises without
      # it. Installed here rather than left to a separate step an adopter can miss.
      #
      # invoke, not generate: the latter shells out to bin/rails, which is absent when the
      # generator runs anywhere but an application root.
      def install_migrations
        invoke 'hyrax:doi:migrations', [], destination_root:
      end

      private

      # destination_root is the engine's own root when the generator is invoked from within
      # the engine -- running the suite, or a developer trying it out -- so fall back to the
      # application it is being installed into.
      def app_path(*segments)
        root = destination_root
        root = Rails.root.to_s if root.blank? || root == Hyrax::DOI::Engine.root.to_s
        File.join(root, *segments)
      end
    end
  end
end
