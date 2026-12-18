# frozen_string_literal: true

require_relative "test_helper"
require "active_support/all"
require "inferno_suite_generator/test_modules/chained_search_test"

module InfernoSuiteGenerator
  # Covers how a chained search decides which resources to draw its candidate identifiers from,
  # and what it reports when there are none.
  #
  # A chained parameter names the type it chains to ("practitioner:Practitioner.identifier"), and
  # the candidates have to come from that type's scratch. Drawing them from Patient scratch
  # regardless meant any chain onto a non-Patient target found nothing, issued no request, and
  # still failed with a message about the response.
  class ChainedSearchTestTargetTest < Minitest::Test
    # Minimal include host. Only the collaborators the methods under test touch are provided;
    # `skip` is captured rather than raised so the message can be asserted on.
    class ChainHost
      include ChainedSearchTest

      attr_accessor :scratch
      attr_reader :skipped_with, :searches

      def initialize(scratch)
        @scratch = scratch
        @searches = []
        @skipped_with = nil
      end

      def skip(message)
        @skipped_with = message
        throw :skipped
      end

      def search_and_check_response(params)
        @searches << params
      end

      def fetch_all_bundled_resources = []
    end

    # A host for a test inside a group: it also has the group's own scratch, keyed by patient id,
    # and records assertions instead of raising them.
    class GroupChainHost < ChainHost
      attr_reader :assertions

      def initialize(scratch, group_scratch)
        super(scratch)
        @group_scratch = group_scratch
        @assertions = []
      end

      def scratch_resources = @group_scratch

      def resource_type = "Composition"

      def assert(passed, message)
        @assertions << [passed, message]
      end
    end

    # Stand-ins for the FHIR models: the code under test only reads resourceType and the
    # identifier's system and value.
    Identifier = Struct.new(:system, :value)
    Resource = Struct.new(:resourceType, :identifier)

    IDENTIFIER = Identifier.new("http://ns.electronichealth.net.au/id/hi/hpii/1.0", "8003611566719005").freeze

    def practitioner = Resource.new("Practitioner", [IDENTIFIER])

    def patient = Resource.new("Patient", [IDENTIFIER])

    def test_chain_target_drives_the_scratch_key
      host = ChainHost.new({})

      assert_equal %i[patient_resources], host.chain_target_scratch_keys("Patient")
      assert_equal %i[practitioner_resources], host.chain_target_scratch_keys("Practitioner")
    end

    # Included resources are keyed by downcase and a test's own scratch by snake_case, so both
    # spellings are accepted for a multi-word target rather than one being guessed.
    def test_multi_word_target_accepts_both_scratch_conventions
      host = ChainHost.new({})

      assert_equal %i[practitioner_role_resources practitionerrole_resources],
                   host.chain_target_scratch_keys("PractitionerRole")
    end

    def test_resources_are_read_from_the_target_scratch_not_patient_scratch
      host = ChainHost.new(
        patient_resources: { "pat-1" => [patient] },
        practitioner_resources: { "pat-1" => [practitioner] }
      )

      found = host.chain_target_resources("Practitioner")

      assert_equal ["pat-1"], found.keys
      assert_equal "Practitioner", found["pat-1"].first.resourceType
    end

    def test_chain_onto_a_non_patient_target_finds_its_candidates
      host = ChainHost.new(practitioner_resources: { "pat-1" => [practitioner] })

      candidates = host.all_chain_identifier_values(
        ["pat-1"], host.chain_target_resources("Practitioner"), "Practitioner", nil
      )

      refute_empty candidates, "a Practitioner chain should find the Practitioner in its own scratch"
      assert_equal "8003611566719005", candidates.first[:identifier].value
    end

    # The regression: Practitioner candidates are not in Patient scratch, so the old lookup
    # produced an empty list for every server and every run.
    def test_patient_scratch_holds_no_candidates_for_a_practitioner_chain
      host = ChainHost.new(patient_resources: { "pat-1" => [patient] })

      candidates = host.all_chain_identifier_values(
        ["pat-1"], host.scratch[:patient_resources], "Practitioner", nil
      )

      assert_empty candidates
    end

    def test_no_candidates_skips_without_issuing_a_request
      host = ChainHost.new({})

      catch(:skipped) do
        host.run_chain_search_test_clean(
          "practitioner:Practitioner.identifier", ["pat-1"], nil, ["practitioner"], nil
        )
        flunk "expected the test to skip when no candidate identifier could be built"
      end

      assert_empty host.searches, "no request should be made when there is nothing to search on"
      assert_match(/No Practitioner resource/, host.skipped_with)
      assert_match(/Nothing was requested from the server/, host.skipped_with)
    end

    def composition = Resource.new("Composition", [])

    def run_patient_chain(host, patient_ids)
      catch(:skipped) do
        host.run_chain_search_test_clean("patient:Patient.identifier", patient_ids,
                                         host.scratch[:patient_resources], ["subject"], nil)
      end
    end

    # The AU Core 3.0.0-preview1 DVA case: the only patient with the identifier has no
    # Compositions, so a correct server returns nothing for it.
    def test_patient_chain_skips_when_no_candidate_patient_has_group_resources
      host = GroupChainHost.new(
        { patient_resources: { "irvine" => [patient] } },
        { all: [composition], "banks" => [composition] }
      )

      run_patient_chain(host, %w[irvine banks])

      assert_empty host.searches, "no request should be made for a patient the group found nothing for"
      assert_empty host.assertions
      assert_match(/irvine/, host.skipped_with)
      assert_match(/had Composition resources in this group's earlier searches/, host.skipped_with)
    end

    def test_patient_chain_searches_a_candidate_whose_patient_has_group_resources
      host = GroupChainHost.new(
        { patient_resources: { "irvine" => [patient], "banks" => [patient] } },
        { all: [composition], "banks" => [composition] }
      )

      run_patient_chain(host, %w[irvine banks])

      assert_nil host.skipped_with
      assert_equal 1, host.searches.size, "only the patient with Compositions should be searched for"
    end

    # A test run on its own has an empty group scratch, so nothing is known to filter on.
    def test_patient_chain_tries_every_candidate_when_group_resources_are_unknown
      host = GroupChainHost.new(
        { patient_resources: { "irvine" => [patient], "banks" => [patient] } },
        {}
      )

      run_patient_chain(host, %w[irvine banks])

      assert_nil host.skipped_with
      assert_equal 2, host.searches.size
    end

    def test_non_patient_chain_is_not_filtered_by_group_resources
      host = GroupChainHost.new({}, { all: [composition] })

      candidates = [{ patient_id: "pat-1", identifier: IDENTIFIER }]

      assert_equal candidates, host.candidates_with_group_resources(candidates, "Practitioner")
    end
  end
end
