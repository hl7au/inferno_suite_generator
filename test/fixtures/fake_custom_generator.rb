# frozen_string_literal: true

# A custom generator for tests: records its calls, and adds test_id to every group or raises error.
class FakeCustomGenerator
  class << self
    attr_accessor :calls, :test_id, :error

    def reset
      self.calls = []
      self.test_id = "example_custom_test"
      self.error = nil
    end

    def generate(ig_metadata, base_output_dir, template_path, ig_resources = nil)
      raise error if error

      calls << { ig_metadata:, base_output_dir:, template_path:, ig_resources: }
      ig_metadata.groups.each { |group| add_test(group, base_output_dir) }
    end

    private

    def add_test(group, base_output_dir)
      directory = File.join(base_output_dir, InfernoSuiteGenerator::Generator::Naming.snake_case_for_profile(group))
      FileUtils.mkdir_p(directory)
      File.write(File.join(directory, "#{test_id}.rb"), "")
      group.add_test(id: test_id, file_name: "#{test_id}.rb")
    end
  end
end
