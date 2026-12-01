# frozen_string_literal: true

require_relative "test_helper"
require_relative "generator_fixtures"
require "json_schemer"
require "rubygems"

module InfernoSuiteGenerator
  # Loads the config schema and builds configs scoped to one profile or resource type.
  module ConfigSchemaHelpers
    ROOT = File.expand_path("..", __dir__)
    PROFILE = "http://example.org/StructureDefinition/p"
    PROFILE_POINTER = "/configs/profiles/#{PROFILE.gsub("/", "~1")}".freeze

    def schema
      @schema ||= JSON.parse(File.read(CONFIG_SCHEMA_PATH))
    end

    def gemspec
      Gem::Specification.load(File.join(ROOT, "inferno_suite_generator.gemspec"))
    end

    def error_pointers(config)
      JSONSchemer.schema(schema).validate(config).map { |error| error["data_pointer"] }
    end

    def profile_config(options)
      { "configs" => { "profiles" => { PROFILE => options } } }
    end

    def resource_config(options, type = "Patient")
      { "configs" => { "resources" => { type => options } } }
    end

    def search_param(name, options)
      { "search_param" => { name => options } }
    end

    def each_subschema(node, &)
      case node
      when Hash
        yield node
        node.each_value { |value| each_subschema(value, &) }
      when Array then node.each { |value| each_subschema(value, &) }
      end
    end

    def resolve(node)
      node.key?("$ref") ? schema.dig(*node["$ref"].delete_prefix("#/").split("/")).merge(node) : node
    end
  end

  # Criteria 1, 3 and 5: the schema file itself.
  class ConfigSchemaFileTest < Minitest::Test
    include ConfigSchemaHelpers

    def test_schema_ships_in_the_gem_under_a_versioned_id
      assert_equal File.join(ROOT, "schema/config.schema.json"), CONFIG_SCHEMA_PATH
      assert_includes gemspec.files, "schema/config.schema.json"
      assert_equal "https://json-schema.org/draft/2020-12/schema", schema["$schema"]
      assert_equal "https://raw.githubusercontent.com/hl7au/inferno_suite_generator/v#{VERSION}/schema/config.schema.json",
                   schema["$id"]
    end

    def test_json_schemer_is_a_runtime_dependency
      assert_includes gemspec.runtime_dependencies.map(&:name), "json_schemer"
    end

    def test_every_property_has_a_title_and_description
      each_subschema(schema) do |node|
        (node["properties"] || {}).each do |key, property|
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

    def test_every_object_closes_its_properties
      each_subschema(schema) do |node|
        node = resolve(node)
        next unless node["type"] == "object"

        closed = node["additionalProperties"] == false
        assert closed || node.key?("propertyNames"), "object neither closed nor a map: #{node}"
      end
    end

    def test_expectation_description_warns_about_an_empty_list
      generic = schema.dig("properties", "configs", "properties", "generic", "properties")

      assert_match(/no search tests/i, generic.dig("expectation", "description"))
    end
  end

  # Criteria 2, 3 and 4: what one config file may contain.
  class ConfigSchemaRulesTest < Minitest::Test
    include ConfigSchemaHelpers

    UNDOCUMENTED_OPTIONS = {
      "resources_to_create_filter" => "Patient.active.exists()",
      "filter_set" => [[{ "expression" => "Patient.active", "value" => true }]],
      "fixed_values_to_search" => ["code"],
      "exclude_elements_from_must_support" => ["Patient.name"],
      "exclude_slices_from_must_support" => ["Patient.identifier:ihi"],
      "extra_searches" => [{ "type" => "include", "names" => ["patient"], "param" => "medication",
                             "target_resource" => "Medication", "paths" => ["medicationReference"] }]
    }.freeze
    INCLUDE_WITHOUT_NAMES = { "type" => "include", "param" => "m", "target_resource" => "Medication",
                              "paths" => ["x"] }.freeze
    BROKEN_AT_PROFILE_LEVEL = { "comparators" => ["gt"], "multiple_or_expectation" => "SHALL",
                                "multiple_and_expectation" => "MAY" }.freeze
    PROFILE_LEVEL = { "default_values" => "search_default_values.date",
                      "expectation_change" => { "from" => "SHALL", "to" => "SHOULD" } }.freeze

    def test_keys_the_readme_never_documented_are_accepted
      config = profile_config(UNDOCUMENTED_OPTIONS).merge(
        "ig" => { "package_archive_path" => "lib/kit/igs/package.tgz" },
        "suite" => { "extra_imports" => [{ "import_type" => "relative", "import_path" => "../x" }],
                     "rewrite_igs" => "lib/kit/igs/package.tgz" }
      )
      config["configs"]["generic"] = { "rewrite_profile_url" => { PROFILE => "#{PROFILE}|1.0.0" } }

      assert_empty error_pointers(config)
    end

    def test_include_entries_require_names
      config = resource_config({ "extra_searches" => [INCLUDE_WITHOUT_NAMES] })

      assert_equal ["/configs/resources/Patient/extra_searches/0"], error_pointers(config)
    end

    def test_keys_the_code_does_not_read_are_rejected
      dead_keys.each { |pointer, config| assert_includes error_pointers(config), pointer }
      %w[suite_module_name module_name_prefix test_id_prefix].each do |key|
        assert_equal ["/suite/#{key}"], error_pointers({ "suite" => { key => "X" } })
      end
    end

    def dead_keys
      slice = { "slice_id" => "s", "discriminator_path" => "c", "value" => [] }
      {
        "#{PROFILE_POINTER}/extra_searches/0/type" =>
          profile_config({ "extra_searches" => [{ "type" => "search", "params" => ["_id"] }] }),
        "#{PROFILE_POINTER}/must_support" => profile_config({ "must_support" => { "remove_elements" => [] } }),
        "/configs/resources/Patient/slice_discriminator_default_value/0/discriminator_path" =>
          resource_config({ "slice_discriminator_default_value" => [slice] }),
        "/configs/resources/Patient/search_param/name/extra_tests_with" =>
          resource_config(search_param("name", { "extra_tests_with" => [] }))
      }
    end

    def test_unknown_keys_are_rejected_but_map_keys_and_top_level_schema_are_open
      assert_equal ["/suite/titel"], error_pointers({ "suite" => { "titel" => "X" } })
      assert_empty error_pointers(resource_config({}, "Anything").merge("$schema" => "x"))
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

    def test_override_from_takes_one_severity_or_a_list
      rules = [{ "pattern" => "x", "to" => "info", "from" => "error" },
               { "pattern" => "x", "to" => "info", "from" => %w[error warning] }]

      assert_empty error_pointers({ "suite" => { "validation_message_overrides" => rules } })
    end

    def test_profile_search_param_accepts_only_keys_that_work_at_profile_level
      assert_empty error_pointers(profile_config(search_param("date", PROFILE_LEVEL)))
      assert_empty error_pointers(resource_config(search_param("date", PROFILE_LEVEL.merge(BROKEN_AT_PROFILE_LEVEL))))
      BROKEN_AT_PROFILE_LEVEL.each do |key, value|
        assert_includes error_pointers(profile_config(search_param("date", { key => value }))),
                        "#{PROFILE_POINTER}/search_param/date/#{key}"
      end
    end

    def test_search_values_accept_a_constant_name
      param = { "default_values" => "search_default_values.date", "comparators" => "search.comparators" }

      assert_empty error_pointers(resource_config(search_param("birthdate", param)))
    end

    def test_constants
      valid = { "default_fhir_server" => "http://x", "read_ids.patient" => "a, b", "patch_ids.patient" => "a",
                "search.comparators" => %w[gt lt], "anything" => { "nested" => 1 } }
      invalid = { "default_fhir_server" => 1, "read_ids.patient" => [], "patch_ids.patient" => 1 }

      assert_empty error_pointers({ "constants" => valid })
      assert_equal ["/constants/default_fhir_server", "/constants/read_ids.patient", "/constants/patch_ids.patient"],
                   error_pointers({ "constants" => invalid })
    end

    def test_a_single_file_needs_no_keys
      options = { "search_param" => { "x" => {} }, "override_executor" => { "search" => {} } }
      sections = profile_config(options).merge("ig" => {}, "suite" => {}, "constants" => {})
      sections["configs"].merge!("generic" => {}, "resources" => { "Patient" => options.merge("search" => {}) })

      assert_empty error_pointers({})
      assert_empty error_pointers(sections)
    end
  end

  # Criteria 4, 6 and 7: GeneratorConfigKeeper validates the merged config.
  class ConfigKeeperValidationTest < Minitest::Test
    include ConfigSchemaHelpers
    include GeneratorFixtures

    def test_merged_config_requires_ig_id_version_suite_title_and_configs
      error = assert_raises(ArgumentError) { keeper_for({ "ig" => {}, "suite" => {} }) }

      %w[id version].each { |key| assert_match(%r{^- /ig: .*#{key}}, error.message) }
      assert_match(%r{^- /suite: .*title}, error.message)
      assert_match(/^- \(root\): .*configs/, error.message)
    end

    def test_merged_expectation_change_needs_from_and_to
      change = resource_config(search_param("patient", { "expectation_change" => { "from" => "SHALL" } }))
      error = assert_raises(ArgumentError) { keeper_for(default_config.merge("configs" => change["configs"])) }

      assert_match(%r{^- /configs/resources/Patient/search_param/patient/expectation_change: .*to}, error.message)
    end

    def test_keeper_lists_every_error_with_its_pointer
      config = default_config.merge("suite" => { "title" => "X", "links" => [{ "label" => 1 }] }, "extra" => true)
      error = assert_raises(ArgumentError) { keeper_for(config) }

      assert_match(%r{^- /suite/links/0/label: }, error.message)
      assert_match(%r{^- /extra: }, error.message)
    end

    def test_keeper_validates_the_deep_merged_config
      base = default_config.merge("suite" => { "title" => "X", "links" => [] })

      assert_equal "us", keeper_for(base, { "suite" => { "snomed_edition" => "us" } }).snomed_edition
      assert_raises(ArgumentError) { keeper_for(base, { "suite" => { "snomed_edition" => 1 } }) }
    end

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
        paths = configs.map.with_index do |config, index|
          File.join(dir, "#{index}.json").tap { |path| File.write(path, JSON.generate(config)) }
        end
        Generator::GeneratorConfigKeeper.new(paths)
      end
    end
  end
end
