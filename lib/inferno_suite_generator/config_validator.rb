# frozen_string_literal: true

require "json"
require "deep_merge"
require "json_schemer"

module InfernoSuiteGenerator
  CONFIG_SCHEMA_PATH = File.expand_path("../../schema/config.schema.json", __dir__)

  # Validates the generator config, deep-merged as Generator.generate merges it, against the config schema.
  module ConfigValidator
    def self.validate(paths)
      JSONSchemer.schema(merged_config_schema).validate(merge(paths)).map do |error|
        pointer = error["data_pointer"]
        "#{pointer.empty? ? "(root)" : pointer}: #{error["error"]}"
      end
    end

    def self.merge(paths)
      paths.each_with_object({}) do |path, config|
        config.deep_merge!(JSON.parse(File.read(path)))
      rescue JSON::ParserError => e
        raise JSON::ParserError, "#{path}: invalid JSON: #{e.message.lines.first&.chomp}"
      end
    end

    # The schema leaves these keys optional because an override file is partial; the merged config must have them.
    def self.merged_config_schema
      JSON.parse(File.read(CONFIG_SCHEMA_PATH)).tap do |schema|
        schema["required"] = %w[ig suite configs]
        schema.dig("properties", "ig")["required"] = %w[id version]
        schema.dig("properties", "suite")["required"] = %w[title]
        schema.dig("$defs", "expectation_change")["required"] = %w[from to]
      end
    end
  end
end
