# frozen_string_literal: true

require_relative "test_helper"

module InfernoSuiteGenerator
  # A generated test can run before any search test has loaded GroupMetadata, so every
  # template that builds one must load it itself and name it in full.
  class TemplatesGroupMetadataTest < Minitest::Test
    TEMPLATES_DIR = File.expand_path("../lib/inferno_suite_generator/templates", __dir__)

    def templates_using_group_metadata
      Dir[File.join(TEMPLATES_DIR, "*.erb")].select { |path| File.read(path).include?("GroupMetadata") }
    end

    def test_templates_require_group_metadata
      missing = templates_using_group_metadata.reject do |path|
        File.read(path).include?("require 'inferno_suite_generator/core/group_metadata'")
      end

      assert_empty(missing.map { |path| File.basename(path) })
    end

    def test_templates_qualify_group_metadata
      unqualified = templates_using_group_metadata.select do |path|
        File.read(path).match?(/(?<!InfernoSuiteGenerator::)Generator::GroupMetadata/)
      end

      assert_empty(unqualified.map { |path| File.basename(path) })
    end
  end
end
