# frozen_string_literal: true

require_relative "test_helper"
require_relative "generator_fixtures"
require "json_schemer"
require "rubygems"

module InfernoSuiteGenerator
  # The config schema file and its rules, checked per file and through GeneratorConfigKeeper.
  class ConfigSchemaTest < Minitest::Test
    include GeneratorFixtures

    ROOT = File.expand_path("..", __dir__)
    PROFILE = "http://example.org/StructureDefinition/p"
    DEAD_KEYS = {
      "/configs/profiles/#{PROFILE.gsub("/", "~1")}/extra_searches/0/type" =>
        { "configs" => { "profiles" => { PROFILE => { "extra_searches" => [{ "type" => "search", "params" => ["_id"] }] } } } },
      "/configs/profiles/#{PROFILE.gsub("/", "~1")}/must_support" =>
        { "configs" => { "profiles" => { PROFILE => { "must_support" => { "remove_elements" => [] } } } } },
      "/configs/resources/Patient/slice_discriminator_default_value/0/discriminator_path" =>
        { "configs" => { "resources" => { "Patient" => { "slice_discriminator_default_value" => [
          { "slice_id" => "s", "discriminator_path" => "code", "value" => [] }
        ] } } } },
      "/configs/resources/Patient/search_param/name/extra_tests_with" =>
        { "configs" => { "resources" => { "Patient" => { "search_param" => { "name" => { "extra_tests_with" => [] } } } } } },
      "/suite/suite_module_name" => { "suite" => { "suite_module_name" => "X" } },
      "/suite/module_name_prefix" => { "suite" => { "module_name_prefix" => "X" } },
      "/suite/test_id_prefix" => { "suite" => { "test_id_prefix" => "x" } }
    }.freeze

    def schema
      @schema ||= JSON.parse(File.read(CONFIG_SCHEMA_PATH))
    end

    def per_file
      @per_file ||= JSONSchemer.schema(schema)
    end

    def error_pointers(config)
      per_file.validate(config).map { |error| error["data_pointer"] }
    end

    def each_subschema(node, &block)
      case node
      when Hash
        yield node
        node.each_value { |value| each_subschema(value, &block) }
      when Array then node.each { |value| each_subschema(value, &block) }
      end
    end

    def resolve(node)
      node.key?("$ref") ? schema.dig("$defs", node["$ref"].delete_prefix("#/$defs/")).merge(node) : node
    end

    # Criterion 1
    def test_schema_ships_in_the_gem_under_a_versioned_id
      spec = Gem::Specification.load(File.join(ROOT, "inferno_suite_generator.gemspec"))

      assert_equal File.join(ROOT, "schema/config.schema.json"), CONFIG_SCHEMA_PATH
      assert_includes spec.files, "schema/config.schema.json"
      assert_equal "https://json-schema.org/draft/2020-12/schema", schema["$schema"]
      assert_equal "https://raw.githubusercontent.com/hl7au/inferno_suite_generator/v#{VERSION}/schema/config.schema.json",
                   schema["$id"]
    end

    # Criterion 5
    def test_json_schemer_is_a_runtime_dependency
      spec = Gem::Specification.load(File.join(ROOT, "inferno_suite_generator.gemspec"))

      assert_includes spec.runtime_dependencies.map(&:name), "json_schemer"
    end

    def test_every_property_has_a_title_and_description
      each_subschema(schema) do |node|
        node.fetch("properties", {}).each do |key, property|
          property = resolve(property)

          assert property["title"] && property["description"], "#{key} needs a title and description"
        end
      end
    end

    def test_profile_and_resource_options_share_shapes_through_defs
      profile = schema.dig("$defs", "profile_options", "properties")
      resource = schema.dig("$defs", "resource_options", "properties")

      (profile.keys - ["search_param"]).each { |key| assert_equal profile[key], resource[key], key }
      assert(profile.values.all? { |property| property.key?("$ref") })
    end

    # Criterion 2
    def test_keys_the_readme_never_documented_are_accepted
      config = {
        "ig" => { "package_archive_path" => "lib/kit/igs/package.tgz" },
        "suite" => { "extra_imports" => [{ "import_type" => "relative", "import_path" => "../x" }],
                     "rewrite_igs" => "lib/kit/igs/package.tgz" },
        "configs" => {
          "generic" => { "rewrite_profile_url" => { PROFILE => "#{PROFILE}|1.0.0" } },
          "profiles" => { PROFILE => {
            "resources_to_create_filter" => "Patient.active.exists()",
            "filter_set" => [[{ "expression" => "Patient.active", "value" => true }]],
            "fixed_values_to_search" => ["code"],
            "exclude_elements_from_must_support" => ["Patient.name"],
            "exclude_slices_from_must_support" => ["Patient.identifier:ihi"],
            "extra_searches" => [{ "type" => "include", "names" => ["patient"], "param" => "medication",
                                   "target_resource" => "Medication", "paths" => ["medicationReference"] }]
          } }
        }
      }

      assert_empty error_pointers(config)
    end

    def test_include_entries_require_names
      config = { "configs" => { "resources" => { "MedicationRequest" => { "extra_searches" => [
        { "type" => "include", "param" => "medication", "target_resource" => "Medication", "paths" => ["x"] }
      ] } } } }

      assert_equal ["/configs/resources/MedicationRequest/extra_searches/0"], error_pointers(config)
    end

    def test_keys_the_code_does_not_read_are_rejected
      DEAD_KEYS.each do |pointer, config|
        assert_includes error_pointers(config), pointer
      end
    end

    # Criterion 3
    def test_every_object_closes_its_properties
      each_subschema(schema) do |node|
        next unless resolve(node)["type"] == "object"

        assert resolve(node).key?("additionalProperties"), "object without additionalProperties: #{node}"
      end
    end

    def test_unknown_keys_are_rejected_but_map_keys_and_top_level_schema_are_open
      assert_equal ["/suite/titel"], error_pointers({ "suite" => { "titel" => "X" } })
      assert_empty error_pointers({ "$schema" => "x", "configs" => { "resources" => { "Anything" => {} } } })
    end

    def test_booleans_reject_null
      assert_equal ["/suite/fhirpathlab_serve_resources"],
                   error_pointers({ "suite" => { "fhirpathlab_serve_resources" => nil } })
    end

    def test_enums_are_case_sensitive
      rule = { "pattern" => "x", "to" => "Warning" }

      assert_equal ["/suite/validation_message_overrides/0/to"],
                   error_pointers({ "suite" => { "validation_message_overrides" => [rule] } })
    end

    def test_profile_search_param_accepts_only_keys_that_work_at_profile_level
      param = { "default_values" => "search_default_values.date", "expectation_change" => { "from" => "SHALL", "to" => "SHOULD" } }
      broken = { "comparators" => ["gt"], "multiple_or_expectation" => "SHALL", "multiple_and_expectation" => "MAY" }
      profile = ->(values) { { "configs" => { "profiles" => { PROFILE => { "search_param" => { "date" => values } } } } } }
      resource = { "configs" => { "resources" => { "Patient" => { "search_param" => { "date" => param.merge(broken) } } } } }

      assert_empty error_pointers(profile.call(param))
      assert_empty error_pointers(resource)
      broken.each_key do |key|
        assert_includes error_pointers(profile.call(key => broken[key])),
                        "/configs/profiles/#{PROFILE.gsub("/", "~1")}/search_param/date/#{key}"
      end
    end

    def test_search_values_accept_a_constant_name
      param = { "default_values" => "search_default_values.date", "comparators" => "search.comparators" }

      assert_empty error_pointers({ "configs" => { "resources" => { "Patient" => { "search_param" => { "birthdate" => param } } } } })
    end

    def test_constants
      valid = { "default_fhir_server" => "http://x", "read_ids.patient" => "a, b", "patch_ids.patient" => "a",
                "search.comparators" => %w[gt lt], "anything" => { "nested" => 1 } }

      assert_empty error_pointers({ "constants" => valid })
      assert_equal ["/constants/default_fhir_server", "/constants/read_ids.patient", "/constants/patch_ids.patient"],
                   error_pointers({ "constants" => { "default_fhir_server" => 1, "read_ids.patient" => [], "patch_ids.patient" => 1 } })
    end

    # Criterion 4
    def test_a_single_file_needs_no_keys
      options = { "search_param" => { "x" => {} }, "search" => {}, "override_executor" => { "search" => {} } }
      sections = { "ig" => {}, "suite" => {}, "constants" => {},
                   "configs" => { "generic" => {}, "profiles" => { PROFILE => options.except("search") },
                                  "resources" => { "Patient" => options } } }

      assert_empty error_pointers({})
      assert_empty error_pointers(sections)
    end

    def test_expectation_description_warns_about_an_empty_list
      description = schema.dig("properties", "configs", "properties", "generic", "properties", "expectation", "description")

      assert_match(/no search tests/i, description)
    end

    # Criteria 4 and 6
    def test_merged_config_requires_ig_id_version_suite_title_and_configs
      error = assert_raises(ArgumentError) { keeper_for({ "ig" => {}, "suite" => {} }) }

      %w[id version].each { |key| assert_match(%r{^- /ig: .*#{key}}, error.message) }
      assert_match(%r{^- /suite: .*title}, error.message)
      assert_match(/^- \(root\): .*configs/, error.message)
    end

    def test_keeper_lists_every_error_with_its_pointer
      config = default_config.merge("suite" => { "title" => "X", "links" => [{ "label" => 1 }] }, "extra" => true)
      error = assert_raises(ArgumentError) { keeper_for(config) }

      assert_match(%r{^- /suite/links/0/label: }, error.message)
      assert_match(%r{^- /extra: }, error.message)
    end

    def test_keeper_validates_the_deep_merged_config
      base = default_config.merge("suite" => { "title" => "X", "links" => [] })
      override = { "suite" => { "snomed_edition" => "us" } }

      assert_equal "us", keeper_for(base, override).snomed_edition
      assert_raises(ArgumentError) { keeper_for(base, { "suite" => { "snomed_edition" => 1 } }) }
    end

    # Criterion 7
    def test_example_configs_validate_and_point_at_the_schema
      %w[config.example.json config.example2.json].each do |name|
        path = File.join(ROOT, name)

        assert_equal schema["$id"], JSON.parse(File.read(path))["$schema"], name
        Generator::GeneratorConfigKeeper.new([path])
      end
    end

    private

    def keeper_for(*configs)
      Dir.mktmpdir do |dir|
        paths = configs.each_with_index.map do |config, index|
          File.join(dir, "#{index}.json").tap { |path| File.write(path, JSON.generate(config)) }
        end
        Generator::GeneratorConfigKeeper.new(paths)
      end
    end
  end
end
