# frozen_string_literal: true

require_relative "test_helper"
require_relative "../rakelib/config_schema_readme"

module InfernoSuiteGenerator
  # Criterion 8: the README key reference is generated from the schema and kept in sync.
  class ConfigSchemaReadmeTest < Minitest::Test
    README = File.expand_path("../README.md", __dir__)

    def test_readme_reference_matches_the_schema
      assert_equal ConfigSchemaReadme.render, ConfigSchemaReadme.section(File.read(README)),
                   "README is out of date: run rake schema:readme"
    end

    def test_entries_are_nested_lists_with_bold_key_type_default_enum_and_example
      rendered = ConfigSchemaReadme.render

      assert_includes rendered, "- **ig** (object): "
      assert_match(/^  - \*\*snomed_edition\*\* \(string, default: `"au"`\): .+\n    - Example: `"au"`$/, rendered)
      assert_match(/^      - \*\*first_class_profile\*\* \(string, one of: `"read"`, `"search"`\): /, rendered)
      assert_match(/^    - \*\*\\<profile URL>\*\* \(object\): /, rendered)
    end

    def test_check_fails_when_the_readme_drifts
      stale = File.read(README).sub("- **ig** (object): ", "- **ig** (object): stale ")

      refute_equal ConfigSchemaReadme.render, ConfigSchemaReadme.section(stale)
      assert_equal ConfigSchemaReadme.render, ConfigSchemaReadme.section(ConfigSchemaReadme.replace(stale))
    end
  end
end
