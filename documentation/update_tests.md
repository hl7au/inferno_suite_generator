# update_tests: how UPDATE interaction tests are generated and run

This page is for developers who configure this generator for an IG, or who debug an UPDATE test that skips, fails or ends in error. After reading it you can tell which of the two UPDATE tests a group gets, what each one sends, and where its settings come from.

**The UPDATE test can overwrite data that was on the server before the test run.** It sends IG example bodies to the ids from BasicTest#available_resource_id_list ([basic_test.rb:45-54](../lib/inferno_suite_generator/test_modules/basic_test.rb)). When there are no teardown candidates of the resource type, that is, no CREATE or UPDATE_CREATE test created one earlier in the run, the list falls back to the first 10 ids in scratch[:resource_ids]. Those are the ids of the IG examples from demodata.yml plus ids that earlier read and search tests found on the server. A PUT to an id the server already has replaces that resource, and a PUT to a demodata id the server lacks creates it. Run the suite only against a server whose data you can lose, or run a CREATE test of the same type first.

To generate the tests you need a generator config and an IG package whose CapabilityStatement declares the update interaction. To run them you need the FHIR server under test and the FHIRPath service at the address in the FHIRPATH_URL environment variable. The tests call that service to check which reference paths a body has and to apply resources_to_create_filter.

Source files:

Generation

- [lib/inferno_suite_generator.rb](../lib/inferno_suite_generator.rb) (Generator#generate, Generator#generate_update_tests)
- [lib/inferno_suite_generator/generators/update_test_generator.rb](../lib/inferno_suite_generator/generators/update_test_generator.rb) (UpdateTestGenerator, UpdateTestGenerator.generate, UpdateTestGenerator.update_interaction, UpdateTestGenerator.update_create_supported)
- [lib/inferno_suite_generator/generators/basic_test_generator.rb](../lib/inferno_suite_generator/generators/basic_test_generator.rb) (BasicTestGenerator, BasicTestGenerator#generate)
- [lib/inferno_suite_generator/templates/update.rb.erb](../lib/inferno_suite_generator/templates/update.rb.erb) (the generated test template)
- [lib/inferno_suite_generator/utils/generator_constants.rb](../lib/inferno_suite_generator/utils/generator_constants.rb) (TEMPLATE_TYPES, CLASS_NAME_SUFFIXES, TEST_ID_SUFFIXES, TEMPLATE_FILES_MAP)
- [lib/inferno_suite_generator/core/config/generators.rb](../lib/inferno_suite_generator/core/config/generators.rb) (GeneratorConfigKeeper#exclude_resource?)
- [lib/inferno_suite_generator/core/config/getters.rb](../lib/inferno_suite_generator/core/config/getters.rb) (GeneratorConfigKeeper#resource_to_create_filter)
- [lib/inferno_suite_generator/extractors/group_metadata_extractor.rb](../lib/inferno_suite_generator/extractors/group_metadata_extractor.rb) (GroupMetadataExtractor#interactions, GroupMetadataExtractor#update_create, GroupMetadataExtractor#update_create_expectation)
- [lib/inferno_suite_generator/core/group_metadata.rb](../lib/inferno_suite_generator/core/group_metadata.rb) (GroupMetadata#add_test)

Runtime

- [lib/inferno_suite_generator/test_modules/update_test.rb](../lib/inferno_suite_generator/test_modules/update_test.rb) (UpdateTest, the module every generated UPDATE test includes)
- [lib/inferno_suite_generator/test_modules/basic_test.rb](../lib/inferno_suite_generator/test_modules/basic_test.rb) (BasicTest#available_resource_id_list, BasicTest#resource_payload_for_input, BasicTest#register_teardown_candidate, BasicTest#register_resource_id)
- [lib/inferno_suite_generator/utils/create_test_helpers.rb](../lib/inferno_suite_generator/utils/create_test_helpers.rb) (CreateTestHelpers#update_resource_by_references)
- [lib/inferno_suite_generator/utils/reference_initializer.rb](../lib/inferno_suite_generator/utils/reference_initializer.rb) (ReferenceInitializer#initiate_references_keeper)
- [lib/inferno_suite_generator/utils/references_keeper.rb](../lib/inferno_suite_generator/utils/references_keeper.rb) (ReferencesKeeper)

Tests

- [test/update_test_perform_update_new_test.rb](../test/update_test_perform_update_new_test.rb)
- [test/group_metadata_extractor_update_create_test.rb](../test/group_metadata_extractor_update_create_test.rb)

Run one of them from the repo root with `bundle exec ruby -Ilib -Itest test/update_test_perform_update_new_test.rb`, or all tests with `bundle exec rake test`.

---

## 1. What

```ruby
def generate_update_tests
  UpdateTestGenerator.generate(ig_metadata, base_output_dir)
end
```

An UPDATE test checks that a FHIR server accepts a resource through the update interaction (`PUT [base]/RESOURCE_TYPE/id`). The generator writes up to two tests per group, one per test_type of UpdateTestGenerator:

- UPDATE sends bodies to ids that already exist on the server and checks that the server returns 200 with a higher versionId.
- UPDATE_CREATE sends a body to a new random id and checks that the server creates the resource with 201 (update as create).

The work is split in two:

- Generation (this gem, once per IG). Generator#generate_update_tests writes the test files to BASE_OUTPUT_DIR/PROFILE_IDENTIFIER/. Each file holds a class that inherits from Inferno::Test and includes InfernoSuiteGenerator::UpdateTest. Each test is also appended to the group's GroupMetadata#tests list.
- Runtime (Inferno, every test run). The generated class calls the executor from the table below.

The two tests differ in these values, all set in UpdateTestGenerator (update_test_generator.rb:13-14 and 91-106) and BasicTestGenerator (basic_test_generator.rb:69-70 and 90-91). They also differ in the expectation, `optional` and references_mapping_input ([Step G2](#step-g2-render-updaterberb)). The examples are for a Patient group.

| | UPDATE test | UPDATE_CREATE test |
|---|---|---|
| test_type | UPDATE | UPDATE_CREATE |
| option (test_id_option, the "option" in the group's test_kinds) | "update" | "update_new" |
| title suffix (humanized_option) | "Update" | "Update (Create)" |
| executor (the run block) | perform_update_test | perform_update_new_test |
| when generated | always rendered | only when updateCreate is true |
| class | PatientUPDATEUpdateTest | PatientUPDATE_CREATEUpdateTest |
| file | patient/patient_update_update_test.rb | patient/patient_update_create_update_test.rb |
| id | IG_TEST_ID_PREFIX_VERSION_patient_update_update_test | IG_TEST_ID_PREFIX_VERSION_patient_update_new_update_test |

"Always rendered" means for every group that passes both skip rules in [Step G1](#step-g1-loop-over-groups-and-skip).

## 2. Why

- Two tests, because the CapabilityStatement declares two separate capabilities: the update interaction, and updateCreate, which says whether the server lets a client choose the id of a new resource. A server can support the first without the second.
- Bodies stay out of the generated code. Both tests take them from demodata.yml (resource_body_list), as CREATE tests do.
- References must point at real server resources. UpdateTest includes CreateTestHelpers and ReferenceInitializer, so it rewrites reference paths with ids from the server the same way a CREATE test does ([create_tests.md](create_tests.md), Steps R1 and R3).
- resources_to_create_filter is shared with CREATE tests, because the UPDATE_CREATE test also creates a new resource and the server may accept only some shapes of it.
- The UPDATE test prefers resources the suite created itself. It takes ids from scratch[:teardown_candidates], which CREATE and UPDATE_CREATE tests fill, before ids of resources that were on the server already.

## 3. How (step by step)

### Generation

#### Step G0: Entry point

1. Generator#generate calls generate_update_tests after generate_create_tests and before generate_patch_tests ([lib/inferno_suite_generator.rb:55-57](../lib/inferno_suite_generator.rb)).
2. Generator#generate_update_tests calls UpdateTestGenerator.generate(ig_metadata, base_output_dir) (lib/inferno_suite_generator.rb:168-170). Unlike CreateTestGenerator.generate, it takes no ig_resources.

#### Step G1: Loop over groups and skip

UpdateTestGenerator.generate ([update_test_generator.rb:19-27](../lib/inferno_suite_generator/generators/update_test_generator.rb)) walks ig_metadata.groups and skips a group when either rule holds:

1. Config skip: Registry.get(:config_keeper).exclude_resource?(group.profile_url, group.resource) is truthy. It checks skip_generation, then skip, under configs.profiles.PROFILE_URL and configs.resources.RESOURCE_TYPE (generators.rb:43-46).
2. No update interaction: UpdateTestGenerator.update_interaction(group) (update_test_generator.rb:29-31) finds no entry in group.interactions with code "update". The expectation (SHALL, SHOULD, MAY) does not matter; any declared update gets a test.

A skipped group gets neither test, even if its CapabilityStatement entry sets updateCreate to true. For every other group:

1. The UPDATE test is always rendered: UpdateTestGenerator.new(group, base_output_dir, ig_metadata, "UPDATE").generate (update_test_generator.rb:24).
2. The UPDATE_CREATE test is rendered only when UpdateTestGenerator.update_create_supported(group) is true, that is, when group_metadata.update_create == true (update_test_generator.rb:25 and 33-35).

group_metadata.update_create and group_metadata.update_create_expectation come from the IG's CapabilityStatement, read by GroupMetadataExtractor ([group_metadata_extractor.rb:196-208](../lib/inferno_suite_generator/extractors/group_metadata_extractor.rb)):

| Value | Source | Default |
|-------|--------|---------|
| update_create | updateCreate of the resource's rest.resource entry | false |
| update_create_expectation | the capabilitystatement-expectation extension on updateCreate, read with FHIRPath from the raw CapabilityStatement | "MAY", also when the raw CapabilityStatement is missing |
| expectation of the update interaction | the first extension of the interaction (group_metadata_extractor.rb:184-194) | "SHALL" |

metadata.yml leaves out update_create and update_create_expectation when update_create is not true (GroupMetadata#omitted_attributes, group_metadata.rb:123-125).

#### Step G2: Render update.rb.erb

template_type is TEMPLATE_TYPES[:UPDATE] ("update", update_test_generator.rb:40), so BasicTestGenerator#template reads templates/update.rb.erb (TEMPLATE_FILES_MAP, generator_constants.rb:58) and BasicTestGenerator#output renders it with ERB against the generator instance. The template calls:

| Template value | Method | Result |
|----------------|--------|--------|
| outer module | BasicTestGenerator#suite_module_name | suite.title without spaces plus "TestKit" |
| inner module | BasicTestGenerator#module_name | ig_module_name_prefix plus reformatted_version.upcase |
| class | BasicTestGenerator#class_name | upper camel profile name, test_type, then "UpdateTest" (basic_test_generator.rb:90-91) |
| title, description | UpdateTestGenerator#conformance_expectation, BasicTestGenerator#resource_type, UpdateTestGenerator#humanized_option | UPDATE: the expectation of the update interaction. UPDATE_CREATE: group_metadata.update_create_expectation (update_test_generator.rb:52-59) |
| `optional` | UpdateTestGenerator#optional? | written when the expectation is not "SHALL" (update_test_generator.rb:61-63), so an UPDATE_CREATE test with the default "MAY" is optional |
| references_mapping_input | UpdateTestGenerator#references_mapping_should_be_shown? | declared only in the UPDATE_CREATE test, and only if group_metadata.references is present (update_test_generator.rb:81-83) |
| id | BasicTestGenerator#test_id | IG_TEST_ID_PREFIX_VERSION_PROFILE_IDENTIFIER_OPTION_update_test, where OPTION is "update" or "update_new" (basic_test_generator.rb:69-70) |
| resource_to_create_filter | UpdateTestGenerator#resource_to_create_filter | the resources_to_create_filter config value between single quotes, not escaped, or nil (update_test_generator.rb:85-87, update.rb.erb:44-51) |
| run block | UpdateTestGenerator#executor | perform_update_test or perform_update_new_test |

The rendered class also defines self.demodata (loads demodata.yml from the parent folder), self.metadata (loads metadata.yml from its own folder) and references_keeper (ReferencesKeeper.get_or_create_instance(url), memoised with `||=`).

resource_to_create_filter is the same config key as for CREATE tests, set per profile or per resource type ([create_tests.md](create_tests.md#resources_to_create_filter) lists the expressions that do not work). It is rendered into both tests, but only perform_update_new_test reads it, through BasicTest#resource_payload_for_input (basic_test.rb:23-36). perform_update_test takes every body of the type without the filter (update_test.rb:99-104).

The UPDATE test has no references_mapping_input, yet perform_update_test also calls initiate_references_keeper (update_test.rb:77). There the input falls back to ReferenceInitializer's default method, which returns nil (reference_initializer.rb:22), so the UPDATE test uses only the ids found by the server search, or the ids an earlier test left in the keeper.

#### Step G3: Write the file and register the test

BasicTestGenerator#generate (basic_test_generator.rb:116-126), once per rendered test:

1. FileUtils.mkdir_p(BASE_OUTPUT_DIR/PROFILE_IDENTIFIER).
2. File.write of class_name.underscore plus ".rb", for example patient_update_update_test.rb and patient_update_create_update_test.rb. This overwrites an existing file, including edits made by hand.
3. group_metadata.add_test(id: test_id, file_name:, kind: "update", option: test_id_option). The option comes from UpdateTestGenerator#test_details (update_test_generator.rb:73-75), and GroupMetadata#add_test stores kind and option in the group's test_kinds (group_metadata.rb:83-94). GroupGenerator later turns each tests entry into a require_relative and a `test from:` line in the group file.

### Runtime

To be written.

## 4. Diagrams

To be written.
