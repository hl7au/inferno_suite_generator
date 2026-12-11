# frozen_string_literal: true

require_relative "test_helper"
require "inferno/dsl/fhir_resource_validation"

module InfernoSuiteGenerator
  # ValidationMessageOverrides hooks a non-public inferno_core method and reads
  # ValidatorIssue internals, so the gemspec's inferno_core range alone cannot
  # catch a breaking change there. Fail loudly if an inferno_core release moves them.
  class InfernoCoreCompatibilityTest < Minitest::Test
    VALIDATOR = Inferno::DSL::FHIRResourceValidation::Validator
    VALIDATOR_ISSUE = Inferno::DSL::FHIRResourceValidation::ValidatorIssue

    def test_validator_defines_mark_issues_for_filtering
      assert VALIDATOR.private_method_defined?(:mark_issues_for_filtering) ||
             VALIDATOR.method_defined?(:mark_issues_for_filtering),
             "#{VALIDATOR} no longer defines mark_issues_for_filtering"
    end

    def test_validator_issue_exposes_what_overrides_read_and_write
      %i[raw_issue raw_issue= slice_info severity location message].each do |method|
        assert VALIDATOR_ISSUE.method_defined?(method), "#{VALIDATOR_ISSUE} no longer defines ##{method}"
      end
    end
  end
end
