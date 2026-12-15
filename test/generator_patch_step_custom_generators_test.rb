# frozen_string_literal: true

require_relative "test_helper"
require_relative "generator_fixtures"
require "inferno_suite_generator"

module InfernoSuiteGenerator
  # A kit opts in to a custom generator at the patch step through
  # configs.generic.register_generators with test_type "patch".
  class GeneratorPatchStepCustomGeneratorsTest < Minitest::Test
    include GeneratorFixtures

    FAKE_GENERATOR_SOURCE = <<~RUBY
      class %<class_name>s
        class << self
          attr_accessor :calls, :test_id, :error

          def generate(ig_metadata, base_output_dir, template_path, ig_resources = nil)
            raise error if error

            (self.calls ||= []) << { ig_metadata:, base_output_dir:, template_path:, ig_resources: }
            ig_metadata.groups.each do |group|
              directory = File.join(base_output_dir, InfernoSuiteGenerator::Generator::Naming.snake_case_for_profile(group))
              FileUtils.mkdir_p(directory)
              File.write(File.join(directory, "\#{test_id}.rb"), "")
              group.add_test(id: test_id, file_name: "\#{test_id}.rb")
            end
          end
        end
      end
    RUBY

    def test_registered_generator_receives_ig_resources_and_group_metadata
      group = build_group_metadata
      ig_resources = Object.new

      in_kit(group:, ig_resources:) do |generator, fake|
        generator.generate_patch_tests

        call = fake.calls.sole
        assert_same ig_resources, call[:ig_resources]
        assert_equal [group], call[:ig_metadata].groups
        assert_equal File.expand_path("template.rb.erb"), call[:template_path]
      end
    end

    def test_added_test_comes_last_in_the_generated_group_file
      group = build_group_metadata(tests: [{ id: "example_patient_validation_test",
                                             file_name: "example_patient_validation_test.rb" }])

      in_kit(group:) do |generator, fake|
        fake.test_id = "example_patient_custom_item_test"
        generator.generate_patch_tests
        generator.generate_groups

        assert_equal %w[example_patient_validation_test example_patient_custom_item_test],
                     group_file_test_ids(generator)
      end
    end

    def test_added_read_test_of_a_delayed_group_still_comes_last
      group = build_group_metadata(resource: "Observation",
                                   tests: [{ id: "example_observation_validation_test",
                                             file_name: "example_observation_validation_test.rb" }])

      in_kit(group:) do |generator, fake|
        fake.test_id = "example_observation_can_read_item_test"
        generator.generate_patch_tests
        generator.generate_groups

        assert_equal %w[example_observation_validation_test example_observation_can_read_item_test],
                     group_file_test_ids(generator)
      end
    end

    def test_error_in_a_patch_step_generator_stops_generation
      in_kit(group: build_group_metadata) do |generator, fake|
        fake.error = "catalogue is broken"

        error = assert_raises(RuntimeError) { generator.generate_patch_tests }
        assert_equal "catalogue is broken", error.message
      end
    end

    def test_error_in_a_read_step_generator_is_only_logged
      in_kit(group: build_group_metadata, test_type: "read") do |generator, fake|
        fake.error = "catalogue is broken"

        assert_output(/Error loading custom generator: catalogue is broken/) do
          generator.generate_custom_tests_with_type("read")
        end
      end
    end

    def test_nothing_registered_leaves_group_tests_untouched
      read_test = { id: "example_observation_read_test", file_name: "example_observation_read_test.rb" }
      untested = build_group_metadata(name: "untested", tests: nil)
      delayed = build_group_metadata(resource: "Observation", tests: [read_test])
      generator = build_generator([untested, delayed], nil)

      with_config_keeper { generator.generate_patch_tests }

      refute untested.to_hash.key?(:tests)
      assert_equal [read_test], delayed.tests
    end

    def test_config_schema_accepts_the_patch_step
      register = [{ "path_to_generator" => "generator.rb", "generator_class" => "Example",
                    "path_to_template" => "template.rb.erb", "test_type" => "patch" }]
      config = default_config.merge("configs" => { "generic" => { "register_generators" => register } })

      Dir.mktmpdir do |dir|
        path = File.join(dir, "config.json")
        File.write(path, JSON.generate(config))

        assert_empty ConfigValidator.validate([path])
      end
    end

    private

    def in_kit(group:, ig_resources: nil, test_type: "patch")
      class_name = "FakePatchStepGenerator#{name.gsub(/\W/, "")}"
      Dir.mktmpdir do |dir|
        Dir.chdir(dir) do
          File.write("generator.rb", format(FAKE_GENERATOR_SOURCE, class_name:))
          register = [{ "path_to_generator" => "generator.rb", "generator_class" => class_name,
                        "path_to_template" => "template.rb.erb", "test_type" => test_type }]
          with_config_keeper({ "configs" => { "generic" => { "register_generators" => register } } }) do
            yield build_generator([group], ig_resources), load_fake(class_name)
          end
        end
      end
    end

    def load_fake(class_name)
      require File.expand_path("generator.rb")
      Object.const_get(class_name).tap { |fake| fake.test_id ||= "example_custom_test" }
    end

    def build_generator(groups, ig_resources)
      Generator.new(nil).tap do |generator|
        generator.ig_metadata = build_ig_metadata(groups:)
        generator.ig_resources = ig_resources
      end
    end

    def group_file_test_ids(generator)
      group_file = Dir[File.join(generator.base_output_dir, "*_group.rb")].sole
      File.read(group_file).scan(/test from: :(\w+)/).flatten
    end
  end
end
