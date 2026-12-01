# frozen_string_literal: true

require "json"
require "deep_merge"
require "json_schemer"
require_relative "config/getters"
require_relative "config/extractors"
require_relative "config/generators"
require_relative "config/constants"
require_relative "config/utils"

module InfernoSuiteGenerator
  CONFIG_SCHEMA_PATH = File.expand_path("../../../schema/config.schema.json", File.dirname(__FILE__))

  class Generator
    # Manages configuration for the InfernoSuiteGenerator
    #
    # This class is responsible for loading, validating, and providing access to
    # configuration settings used throughout the test suite generation process.
    class GeneratorConfigKeeper
      include Getters
      include Extractors
      include Generators
      include Constants
      include Utils

      attr_reader :config, :version, :config_file_paths

      def initialize(config_file_paths)
        @config_file_paths = config_file_paths
        @cache = {}
        load_config
        validate_config
      end

      def reload
        @cache = {}
        load_config
        validate_config
        @config
      end

      def suite_module_name
        "#{module_name_prefix}TestKit"
      end

      def module_directory
        "#{test_id_prefix}_test_kit"
      end

      def module_name_prefix
        title.delete(" ")
      end

      def test_id_prefix
        title.downcase.tr(" ", "_")
      end

      def result_folder
        "./lib/#{module_directory}/generated/"
      end

      def related_result_folder
        "/lib/#{module_directory}/generated/"
      end

      def ig_deps_path
        "lib/#{module_directory}/igs/"
      end

      def main_file_path
        "lib/#{module_directory}.rb"
      end

      private

      def load_config
        all_configs_exists = @config_file_paths.map { |path_str| File.exist?(path_str) }.all?
        raise ArgumentError, "Configuration file not found: #{@config_file_paths.join(", ")}" unless all_configs_exists

        begin
          prepare_config_hash
          @version = get("ig.version", [])
        rescue JSON::ParserError => e
          raise ArgumentError, "Invalid JSON in configuration file: #{e.message}"
        end
      end

      def prepare_config_hash
        # @type var config_hash: Hash[untyped, untyped]
        config_hash = {}
        @config_file_paths.each do |config_file_path|
          config_hash.deep_merge!(JSON.parse(File.read(config_file_path)))
        end
        @config = config_hash
      end

      def validate_config
        errors = JSONSchemer.schema(merged_config_schema).validate(@config).map do |error|
          "- #{error["data_pointer"].empty? ? "(root)" : error["data_pointer"]}: #{error["error"]}"
        end
        raise ArgumentError, "Invalid configuration:\n#{errors.join("\n")}" if errors.any?
      end

      # Single files may be partial; only the merged config must name the IG and the suite.
      def merged_config_schema
        JSON.parse(File.read(CONFIG_SCHEMA_PATH)).tap do |schema|
          schema["required"] = %w[ig suite configs]
          schema["properties"]["ig"]["required"] = %w[id version]
          schema["properties"]["suite"]["required"] = %w[title]
          schema["$defs"]["expectation_change"]["required"] = %w[from to]
        end
      end
    end
  end
end
