# frozen_string_literal: true

require_relative "test_helper"
require_relative "generator_fixtures"

module InfernoSuiteGenerator
  # The README's config documentation states what the code does.
  class ReadmeConfigFactsTest < Minitest::Test
    include GeneratorFixtures

    README = File.read(File.expand_path("../README.md", __dir__))

    def suite_key_entry(key)
      README[/^- \*\*`#{key}`\*\*:.*$/] || flunk("README has no Suite section entry for #{key}")
    end

    def test_extra_json_paths_is_described_as_fhir_bundles_not_configs
      entry = suite_key_entry("extra_json_paths")

      assert_includes entry, "FHIR Bundle"
      refute_match(/configs? to merge/, entry)
    end

    def test_fhirpathlab_url_default_matches_the_code
      documented = suite_key_entry("fhirpathlab_url")[/Defaults to `([^`]+)`/, 1]

      assert_equal build_config_keeper.fhirpathlab_url, documented
    end

    def test_no_fhirpathlab_url_env_var_is_claimed
      refute README.include?("FHIRPATHLAB_URL` env"), "README claims a FHIRPATHLAB_URL env var"
      Dir[File.expand_path("../lib/**/*", __dir__)].select { |f| File.file?(f) }.each do |file|
        refute_match(/ENV\[["']FHIRPATHLAB_URL/, File.read(file), file)
      end
    end

    def test_how_values_are_combined_section_states_the_rules_tested_below
      section = README[/^### How values are combined\n(.*?)(?=^#)/m, 1] || flunk("No 'How values are combined'")

      assert_includes section, "Arrays are concatenated and de-duplicated"
      assert_includes section, "`null` never overrides a value"
      assert_includes section, "`false` on a profile does not turn off `true` on its resource type"
    end

    def test_files_merge_and_constants_resolve_as_documented
      keeper = keeper_from_files(
        { "suite" => { "tags" => %w[a b], "name" => "x" }, "constants" => { "list.x" => [1, 2] } },
        { "suite" => { "tags" => %w[b c], "name" => nil } }
      )

      assert_equal %w[a b c], keeper.get("suite.tags")
      assert_equal "x", keeper.get("suite.name")
      assert_equal [1, 2], keeper.resolve_from_constants("list.x")
    end

    def test_false_on_a_profile_falls_through_to_its_resource_type
      keeper = keeper_from_files(
        { "configs" => { "profiles" => { "P" => { "flag" => false } }, "resources" => { "R" => { "flag" => true } } } }
      )

      assert keeper.resolve_value("P", "R", "flag")
    end

    private

    def keeper_from_files(*configs)
      Dir.mktmpdir do |dir|
        paths = [default_config, *configs].each_with_index.map do |config, index|
          File.join(dir, "#{index}.json").tap { |path| File.write(path, JSON.generate(config)) }
        end
        Generator::GeneratorConfigKeeper.new(paths)
      end
    end
  end
end
