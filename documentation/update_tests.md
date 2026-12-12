# update_tests: how UPDATE interaction tests are generated and run

This page is for developers who configure this generator for an IG, or who debug an UPDATE test that skips, fails or ends in error. After reading it you can tell which of the two UPDATE tests a group gets, what each one sends, and where its settings come from.

**The UPDATE test can overwrite data that was on the server before the test run.** It sends IG example bodies to the ids from BasicTest#available_resource_id_list ([basic_test.rb:45-54](../lib/inferno_suite_generator/test_modules/basic_test.rb)). When there are no teardown candidates of the resource type, that is, no CREATE or UPDATE_CREATE test created one earlier in the run, the list falls back to the first 10 ids in scratch[:resource_ids]. Those are the ids of the IG examples from demodata.yml plus ids that earlier read and search tests found on the server, so the PUT requests replace existing resources. Run the suite only against a server whose data you can lose, or run a CREATE test of the same type first.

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

The two tests differ only in these values, all set in UpdateTestGenerator (update_test_generator.rb:13-14 and 91-106) and BasicTestGenerator (basic_test_generator.rb:69-70 and 90-91). The examples are for a Patient group.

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

To be written.

### Runtime

To be written.

## 4. Diagrams

To be written.
