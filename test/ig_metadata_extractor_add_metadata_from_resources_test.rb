# frozen_string_literal: true

require_relative "test_helper"
require "inferno_suite_generator"

module InfernoSuiteGenerator
  class IGMetadataExtractorAddMetadataFromResourcesTest < Minitest::Test
    GroupMetadata = InfernoSuiteGenerator::Generator::GroupMetadata
    GroupMetadataExtractor = InfernoSuiteGenerator::Generator::GroupMetadataExtractor
    IGMetadataExtractor = InfernoSuiteGenerator::Generator::IGMetadataExtractor

    FakeExtractorResult = Struct.new(:group_metadata)

    class FakeConfigKeeper
      def initialize(skip_profiles: [], groups_order: [])
        @skip_profiles = skip_profiles
        @groups_order = groups_order
      end

      attr_reader :groups_order

      def test_id_prefix
        "example"
      end

      def skip_metadata_extraction?(profile_url, _resource_type)
        @skip_profiles.include?(profile_url)
      end
    end

    FakeStructureDefinition = Struct.new(:type, :url)

    class FakeIGResources
      def initialize(cs_resources, profile_structure_definitions: [])
        @cs_resources = cs_resources
        @profile_structure_definitions = profile_structure_definitions
      end

      attr_reader :cs_resources, :profile_structure_definitions

      def resource_for_profile(url)
        profile_structure_definitions.find { |sd| sd.url == url }&.type
      end
    end

    def setup
      @previous_config_keeper = Registry.get(:config_keeper)
      @calls = []
      @raising_profiles = []
    end

    def teardown
      Registry.register(:config_keeper, @previous_config_keeper)
      Registry.register(:resources_with_multiple_profiles, nil)
    end

    def test_names_each_profile_on_its_own_when_a_type_outside_the_old_list_has_several_profiles
      resource = fhir_resource(
        type: "Organization",
        profile: nil,
        supportedProfile: [
          "http://example.org/StructureDefinition/example-facility",
          "http://example.org/StructureDefinition/example-administrative-zone"
        ]
      )
      subject = build_subject([resource])

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_equal(
        %w[facility administrative_zone],
        subject.metadata.groups.map { |group| Generator::Naming.snake_case_for_profile(group) }
      )
      assert_equal(
        %w[Facility AdministrativeZone],
        subject.metadata.groups.map { |group| Generator::Naming.upper_camel_case_for_profile(group) }
      )
    end

    def test_keeps_the_resource_based_name_for_a_type_with_one_profile
      resource = fhir_resource(
        type: "Condition",
        profile: "http://example.org/StructureDefinition/example-problem",
        supportedProfile: nil
      )
      subject = build_subject([resource])

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_equal(["condition"], subject.metadata.groups.map { |group| Generator::Naming.snake_case_for_profile(group) })
    end

    def test_builds_a_group_for_each_supported_profile_and_the_primary_profile
      resource = fhir_resource(
        type: "Patient",
        profile: "http://example.org/StructureDefinition/primary",
        supportedProfile: [
          "http://example.org/StructureDefinition/supported-1",
          "http://example.org/StructureDefinition/supported-2"
        ]
      )
      subject = build_subject([resource])

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_equal(
        [
          "http://example.org/StructureDefinition/supported-1",
          "http://example.org/StructureDefinition/supported-2",
          "http://example.org/StructureDefinition/primary"
        ],
        subject.metadata.groups.map(&:profile_url)
      )
    end

    def test_strips_pipe_delimited_version_from_supported_profile_before_extraction
      resource = fhir_resource(
        type: "Patient",
        profile: nil,
        supportedProfile: ["http://example.org/StructureDefinition/supported|1.2.3"]
      )
      subject = build_subject([resource])

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_equal(
        ["http://example.org/StructureDefinition/supported"],
        @calls.map { |call| call[:profile_url] }
      )
    end

    def test_orders_each_resources_supported_profile_groups_before_its_own_primary_profile_group
      resource_a = fhir_resource(
        type: "Patient",
        profile: "http://example.org/StructureDefinition/primary-a",
        supportedProfile: ["http://example.org/StructureDefinition/supported-a"]
      )
      resource_b = fhir_resource(
        type: "Observation",
        profile: "http://example.org/StructureDefinition/primary-b",
        supportedProfile: ["http://example.org/StructureDefinition/supported-b"]
      )
      subject = build_subject([resource_a, resource_b])

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_equal(
        [
          "http://example.org/StructureDefinition/supported-a",
          "http://example.org/StructureDefinition/primary-a",
          "http://example.org/StructureDefinition/supported-b",
          "http://example.org/StructureDefinition/primary-b"
        ],
        subject.metadata.groups.map(&:profile_url)
      )
    end

    def test_reorders_groups_according_to_configured_groups_order
      resource_a = fhir_resource(
        type: "Patient",
        profile: "http://example.org/StructureDefinition/primary-a",
        supportedProfile: ["http://example.org/StructureDefinition/supported-a"]
      )
      resource_b = fhir_resource(
        type: "Observation",
        profile: "http://example.org/StructureDefinition/primary-b",
        supportedProfile: ["http://example.org/StructureDefinition/supported-b"]
      )
      subject = build_subject(
        [resource_a, resource_b],
        config_keeper: FakeConfigKeeper.new(
          groups_order: [
            "http://example.org/StructureDefinition/primary-b",
            "http://example.org/StructureDefinition/supported-a"
          ]
        )
      )

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_equal(
        [
          "http://example.org/StructureDefinition/primary-b",
          "http://example.org/StructureDefinition/supported-a",
          "http://example.org/StructureDefinition/primary-a",
          "http://example.org/StructureDefinition/supported-b"
        ],
        subject.metadata.groups.map(&:profile_url)
      )
    end

    def test_ignores_profiles_in_groups_order_that_do_not_exist_in_groups
      resource = fhir_resource(
        type: "Patient",
        profile: "http://example.org/StructureDefinition/primary",
        supportedProfile: ["http://example.org/StructureDefinition/supported"]
      )
      subject = build_subject(
        [resource],
        config_keeper: FakeConfigKeeper.new(
          groups_order: [
            "http://example.org/StructureDefinition/not-in-groups",
            "http://example.org/StructureDefinition/primary"
          ]
        )
      )

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_equal(
        [
          "http://example.org/StructureDefinition/primary",
          "http://example.org/StructureDefinition/supported"
        ],
        subject.metadata.groups.map(&:profile_url)
      )
    end

    def test_skips_supported_profile_flagged_by_config_keeper
      resource = fhir_resource(
        type: "Patient",
        profile: nil,
        supportedProfile: [
          "http://example.org/StructureDefinition/skip-me",
          "http://example.org/StructureDefinition/keep-me"
        ]
      )
      subject = build_subject(
        [resource],
        config_keeper: FakeConfigKeeper.new(skip_profiles: ["http://example.org/StructureDefinition/skip-me"])
      )

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_equal(
        ["http://example.org/StructureDefinition/keep-me"],
        subject.metadata.groups.map(&:profile_url)
      )
    end

    def test_skips_primary_profile_flagged_by_config_keeper
      resource = fhir_resource(
        type: "Patient",
        profile: "http://example.org/StructureDefinition/skip-me",
        supportedProfile: nil
      )
      subject = build_subject(
        [resource],
        config_keeper: FakeConfigKeeper.new(skip_profiles: ["http://example.org/StructureDefinition/skip-me"])
      )

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_empty subject.metadata.groups
      assert_empty @calls
    end

    def test_skips_primary_profile_when_blank
      resource = fhir_resource(type: "Patient", profile: nil, supportedProfile: nil)
      subject = build_subject([resource])

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_empty subject.metadata.groups
      assert_empty @calls
    end

    def test_tolerates_resource_with_no_supported_profiles
      resource = fhir_resource(
        type: "Patient",
        profile: "http://example.org/StructureDefinition/primary",
        supportedProfile: nil
      )
      subject = build_subject([resource])

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_equal(
        ["http://example.org/StructureDefinition/primary"],
        subject.metadata.groups.map(&:profile_url)
      )
    end

    def test_recovers_from_error_extracting_a_supported_profile_and_keeps_other_groups
      resource = fhir_resource(
        type: "Patient",
        profile: "http://example.org/StructureDefinition/primary",
        supportedProfile: [
          "http://example.org/StructureDefinition/broken",
          "http://example.org/StructureDefinition/fine"
        ]
      )
      subject = build_subject([resource])
      @raising_profiles = ["http://example.org/StructureDefinition/broken"]

      _, stderr = capture_io do
        with_stubbed_extractor do
          subject.add_groups_metadata
        end
      end

      assert_equal(
        [
          "http://example.org/StructureDefinition/fine",
          "http://example.org/StructureDefinition/primary"
        ],
        subject.metadata.groups.map(&:profile_url)
      )
      assert_match(
        /Error extracting metadata for profile http:\/\/example\.org\/StructureDefinition\/broken of resource Patient: boom/,
        stderr
      )
    end

    def test_recovers_from_error_extracting_the_primary_profile_and_keeps_other_groups
      resource = fhir_resource(
        type: "Patient",
        profile: "http://example.org/StructureDefinition/broken",
        supportedProfile: ["http://example.org/StructureDefinition/fine"]
      )
      subject = build_subject([resource])
      @raising_profiles = ["http://example.org/StructureDefinition/broken"]

      _, stderr = capture_io do
        with_stubbed_extractor do
          subject.add_groups_metadata
        end
      end

      assert_equal(
        ["http://example.org/StructureDefinition/fine"],
        subject.metadata.groups.map(&:profile_url)
      )
      assert_match(
        /Error extracting metadata for profile http:\/\/example\.org\/StructureDefinition\/broken of resource Patient: boom/,
        stderr
      )
    end

    def test_postprocesses_groups_with_the_ig_resources
      resource = fhir_resource(
        type: "Patient",
        profile: "http://example.org/StructureDefinition/primary",
        supportedProfile: nil
      )
      ig_resources = FakeIGResources.new([resource])
      subject = build_subject([resource], ig_resources:)

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      # delayed_references is populated by IGMetadata#postprocess_groups, which
      # only runs after metadata.groups has been assigned.
      refute_nil subject.metadata.groups.first.delayed_references
    end

    def test_falls_back_to_auto_detected_profiles_when_no_capability_statement_present
      ig_resources = FakeIGResources.new(
        [],
        profile_structure_definitions: [
          FakeStructureDefinition.new("Patient", "http://example.org/StructureDefinition/patient-a"),
          FakeStructureDefinition.new("Patient", "http://example.org/StructureDefinition/patient-b"),
          FakeStructureDefinition.new("Observation", "http://example.org/StructureDefinition/observation-a")
        ]
      )
      subject = build_subject([], ig_resources:)

      with_stubbed_extractor do
        subject.add_groups_metadata
      end

      assert_equal(
        [
          "http://example.org/StructureDefinition/patient-a",
          "http://example.org/StructureDefinition/patient-b",
          "http://example.org/StructureDefinition/observation-a"
        ].sort,
        subject.metadata.groups.map(&:profile_url).sort
      )
      assert_equal(
        ["Observation", "Patient", "Patient"].sort,
        @calls.map { |call| call[:resource].type }.sort
      )
    end

    def test_warns_and_produces_no_groups_when_no_capability_statement_and_no_profile_structure_definitions
      subject = build_subject([])

      _, stderr = capture_io do
        with_stubbed_extractor do
          subject.add_groups_metadata
        end
      end

      assert_empty subject.metadata.groups
      assert_empty @calls
      assert_match(/No CapabilityStatement found/, stderr)
    end

    private

    def fhir_resource(type:, profile:, supportedProfile:) # rubocop:disable Naming/MethodParameterName
      FHIR::CapabilityStatement::Rest::Resource.new(
        "type" => type,
        "profile" => profile,
        "supportedProfile" => supportedProfile
      )
    end

    def build_subject(cs_resources, config_keeper: FakeConfigKeeper.new, ig_resources: nil)
      Registry.register(:config_keeper, config_keeper)
      IGMetadataExtractor.new(ig_resources || FakeIGResources.new(cs_resources))
    end

    def with_stubbed_extractor(&block)
      factory = lambda do |resource_capabilities, profile_url, _ig_metadata, _ig_resources|
        @calls << { resource: resource_capabilities, profile_url: profile_url }
        raise "boom" if @raising_profiles.include?(profile_url)

        group = GroupMetadata.new(
          name: profile_url.split("StructureDefinition/").last.tr("-", "_"),
          resource: resource_capabilities.type,
          profile_url: profile_url,
          searches: [],
          references: []
        )
        FakeExtractorResult.new(group)
      end

      GroupMetadataExtractor.stub(:new, factory, &block)
    end
  end
end
