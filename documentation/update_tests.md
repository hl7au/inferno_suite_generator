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

The run block of each test calls the executor named in the [naming table](#1-what): perform_update_test for UPDATE, perform_update_new_test for UPDATE_CREATE.

Everything below runs inside that run block. `resource`, `response`, `url`, `scratch`, `fhir_update`, `fhir_search` and the assert helpers come from Inferno. After each fhir_update, `resource` is the resource in the response body, not the body that was sent, and it is nil when the response has no body.

#### UPDATE test (perform_update_test)

##### Step U0: Entry point

UpdateTest#perform_update_test ([update_test.rb:27-57](../lib/inferno_suite_generator/test_modules/update_test.rb)) first calls normalized_data (update_test.rb:76-89), which builds the whole list of PUTs, then sends them one by one. Steps U1 to U3 build the list, so their skips happen before any PUT.

##### Step U1: Collect references (ReferenceInitializer#initiate_references_keeper)

normalized_data calls initiate_references_keeper (update_test.rb:77), the same code as CREATE [Step R1](create_tests.md#step-r1-collect-references-referenceinitializerinitiate_references_keeper), with the same connection failures: a host name that cannot be resolved fails the test, a refused connection or any other connection error ends it in error. This test declares no references_mapping_input, so the keeper holds only ids from the server search or ids an earlier test put there.

##### Step U2: Pick the ids (BasicTest#available_resource_id_list)

available_resource_id_list ([basic_test.rb:45-54](../lib/inferno_suite_generator/test_modules/basic_test.rb)) returns the ids to update; normalized_data removes duplicates with uniq.

1. The ids of the resources in scratch[:teardown_candidates] whose resourceType is the test's type. CREATE and UPDATE_CREATE tests that ran earlier put them there. All of them are used, with no limit.
2. If there are none, the first 10 ids of scratch[:resource_ids][TYPE]: the ids of the demodata.yml examples plus ids that earlier read and search tests registered. A PUT to an id the server has replaces that resource. A PUT to a demodata id the server lacks creates the resource if the server supports update as create, and is rejected otherwise. A resource created this way is not registered for teardown and stays on the server.
3. An empty list: `skip "Can't find ID of resource TYPE for UPDATE"` (basic_test.rb:51), for example "Can't find ID of resource Patient for UPDATE".

##### Step U3: Build the bodies (UpdateTest#normalized_data)

For each id, in order:

1. UpdateTest#resource_payload_arr_for_input (update_test.rb:99-104) takes the bodies from BasicTest#resource_body_by_resource_type, with the same profile selection and warnings as CREATE [Step R2](create_tests.md#step-r2-pick-a-body-basictestresource_payload_for_input). resources_to_create_filter is not applied: every body of the type is used.
2. No body: `skip "No TYPE resource provided for update test"` (UpdateTest#skip_message, update_test.rb:119-121). Each body goes through BasicTest#parse_fhir_resource, which turns an exception into a skip with "Can't create resource from provided data: MESSAGE".
3. Each body goes through update_resource_by_references, the same code as CREATE [Step R3](create_tests.md#step-r3-rewrite-references-createtesthelpersupdate_resource_by_references), and its id is set to the target id.
4. The entry stores the id, the body and attempt, the 1-based position of the body in the list. attempt starts again at 1 for each id.

The list holds every body for every id: with 3 ids and 2 bodies it has 6 entries, ordered id 1 body 1, id 1 body 2, id 2 body 1 and so on. create_resource_overrides is not applied.

##### Step U4: Send and check (fhir_update)

For each entry, in list order (update_test.rb:31-54):

1. fhir_update(body, id) sends `PUT [base]/TYPE/id`. A connection failure ends the test at once, as in CREATE [Step R1](create_tests.md#step-r1-collect-references-referenceinitializerinitiate_references_keeper): a host name that cannot be resolved fails it with "Failed to open TCP connection to HOST:PORT (REASON)", a refused connection or any other connection error ends it in error.
2. The entry passes when all four conditions hold:
   1. The status is 200 (EXPECTED_UPDATE_STATUS, update_test.rb:40). 201 and 204 do not count.
   2. The response has a meta.versionId, and its integer value (to_i) is greater than the versionId remembered from the previous PUT. A non-numeric versionId counts as 0.
   3. attempt is greater than 1, so the entry is not the first body for its id.
   4. The id is the same as the id of the previous PUT.
3. The first entry that passes ends the loop and the test passes. The remaining PUTs are not sent.
4. Otherwise the test remembers the id and the response's versionId (0 when the response has none, for example after a 204) and goes on with the next entry.

When no entry passes, the test fails with "Resource version was not updated or status was not 200." (update_test.rb:56). It does not say which condition failed; read the PUTs in the request log.

As a result, the first PUT to each id only sets the baseline version and its status is not checked. The test can pass only when it has at least two bodies to send: two bodies of the type in demodata.yml, or two bodies with the group's profile when some of them have it (Step U3, item 1). A PUT that creates a missing demodata id (201) followed by a PUT that updates it (200, higher versionId) also passes.

perform_update_test calls neither register_teardown_candidate nor register_resource_id, so nothing it sends or creates is registered for teardown.

#### UPDATE_CREATE test (perform_update_new_test)

##### Step N0: Entry point

UpdateTest#perform_update_new_test ([update_test.rb:59-67](../lib/inferno_suite_generator/test_modules/update_test.rb)) calls prepare_resource_for_update_new (update_test.rb:71-74) for the body, then sends it to a new id. Steps N1 to N3 build the body.

##### Step N1: Collect references (ReferenceInitializer#initiate_references_keeper)

initiate_references_keeper (update_test.rb:72) is the same code as CREATE [Step R1](create_tests.md#step-r1-collect-references-referenceinitializerinitiate_references_keeper), with the same connection failures: a host name that cannot be resolved fails the test, a refused connection or any other connection error ends it in error. This test declares references_mapping_input when the group has references, so the user's mapping is added as for a CREATE test. The UPDATE test of the same group runs first on the same keeper. If it already found any reference on the server, the early return in [Step R1](create_tests.md#step-r1-collect-references-referenceinitializerinitiate_references_keeper) skips this step, and the mapping is ignored.

##### Step N2: Pick a body (BasicTest#resource_payload_for_input)

resource_payload_for_input (basic_test.rb:23-30) takes the first body that passes resources_to_create_filter, the same code as CREATE [Step R2](create_tests.md#step-r2-pick-a-body-basictestresource_payload_for_input). resources_to_create_filter applies to the UPDATE_CREATE test only; the UPDATE test uses every body (Step U3). No body left: `skip "No TYPE resource provided for update test"` (UpdateTest#skip_message, update_test.rb:119-121).

##### Step N3: Rewrite references (CreateTestHelpers#update_resource_by_references)

update_resource_by_references (update_test.rb:73) is the same code as CREATE [Step R3](create_tests.md#step-r3-rewrite-references-createtesthelpersupdate_resource_by_references). create_resource_overrides is not applied: there is no step like CREATE Step R4.

##### Step N4: Send and check (fhir_update)

1. The body's id is set to SecureRandom.uuid, a new random id (update_test.rb:61-62).
2. fhir_update(body, id) sends `PUT [base]/TYPE/UUID` (update_test.rb:63). A connection failure ends the test as in Step U4: a host name that cannot be resolved fails it, a refused connection or any other connection error ends it in error.
3. UpdateTest#assert_update_new_success (update_test.rb:113-117) asserts status 201 (EXPECTED_UPDATE_NEW_STATUS). Any other status, 200 included, fails the test with UpdateTest#error_message: "Response status is STATUS. Expected 201, 200 or", a newline and indentation, then "204" (update_test.rb:123-126).

Unlike CREATE Step R5, the test checks neither the resource type nor the id of the response resource.

##### Step N5: Register the created resource

1. BasicTest#register_teardown_candidate appends the response resource to scratch[:teardown_candidates] unless "TYPE/id" is already there (basic_test.rb:56-62).
2. BasicTest#register_resource_id appends its id to scratch[:resource_ids][TYPE] unless it is already there (basic_test.rb:64-70).

Both do nothing when the response has no body. UpdateTestGenerator.generate adds the UPDATE test to the group before the UPDATE_CREATE test (update_test_generator.rb:24-25), so the UPDATE test of the same group runs first and does not see this resource. Tests that run later, such as the PATCH tests of the type, do.

The test passes when the status is 201.

## Known quirks

The runtime behaves as described above, but some of it differs from what the code or the FHIR specification suggests. These problems are recorded in issue vjfd and not fixed yet. File references are relative to lib/inferno_suite_generator/.

1. The UPDATE test accepts only status 200 (test_modules/update_test.rb:40). The module comment (update_test.rb:10-16) says 200, 201 and 204 are supported, and FHIR allows 204 for an update.
2. UpdateTest#assert_update_success (update_test.rb:106-111), which accepts 200 and 204, is never called.
3. UpdateTest#error_message (update_test.rb:123-126) always says "Expected 201, 200 or 204", although the UPDATE_CREATE test accepts only 201 and the UPDATE test only 200. The string also holds a raw newline and indentation.
4. The UPDATE test passes only on an attempt greater than 1 against the same id (update_test.rb:44-47), so the test needs at least two bodies to send: two bodies of the type in demodata.yml, or two with the group's profile when some of them have it (basic_test.rb:105-122). With one body the test always fails with "Resource version was not updated or status was not 200.", not with a skip.
5. With no teardown candidates of the type, available_resource_id_list (test_modules/basic_test.rb:45-54) falls back to the first 10 ids in scratch[:resource_ids], so the UPDATE test overwrites data that was on the server before the run and never restores it. See the warning at the top of this page.
6. create_resource_overrides is applied in neither test. Only CreateTest#apply_create_overrides (test_modules/create_test.rb:40-48) uses it, and update.rb.erb does not define it.
7. resources_to_create_filter applies to the UPDATE_CREATE test, through resource_payload_for_input, but not to the UPDATE test, whose resource_payload_arr_for_input (update_test.rb:99-104) uses every body.
8. Both tests call initiate_references_keeper (update_test.rb:72 and 77), but references_mapping_input is declared only for the UPDATE_CREATE test (generators/update_test_generator.rb:81-83), so the UPDATE test cannot take references from the user. It can reuse a mapping that an earlier CREATE or UPDATE_CREATE test loaded into the shared keeper (Step U1).

## 4. Diagrams

### Generation flow

```mermaid
flowchart TD
    start([Start]) --> loop_a@{ shape: notch-pent, label: "G1: Loop A, for each<br/>group in the IG" }
    loop_a --> skip{"G1: Config skips<br/>the group?"}
    skip -- no --> update{"G1: Group declares<br/>the update interaction?"}
    update -- yes --> render_update["G2: Render the UPDATE test<br/>from update.rb.erb"]
    render_update --> file_update@{ shape: doc, label: "G3: UPDATE test file,<br/>written over any old one" }
    file_update --> register_update["G3: Register the UPDATE<br/>test on the group"]
    register_update --> update_create{"G1: updateCreate is true<br/>for the resource?"}
    update_create -- yes --> render_create["G2: Render the UPDATE_CREATE<br/>test from update.rb.erb"]
    render_create --> file_create@{ shape: doc, label: "G3: UPDATE_CREATE test file,<br/>written over any old one" }
    file_create --> register_create["G3: Register the UPDATE_CREATE<br/>test on the group"]
    register_create --> end_a@{ shape: notch-pent, label: "End of loop A" }
    update_create -- no --> end_a
    skip -- yes --> end_a
    update -- no --> end_a
    end_a --> finish([End])
```

The schemes in this document use the symbols of ISO 5807:1985. A parallelogram is data, a rectangle with a wavy bottom is a file that gets written, a rectangle is a process, a rectangle with double sides is a process described elsewhere, a rhombus is a decision, and a rectangle with cut top corners starts or ends a loop.

### UPDATE test attempt loop

The first step is drawn in [Collect references](create_tests.md#collect-references).

```mermaid
flowchart TD
    start([Start]) --> refs[["U1: Collect references<br/>ReferenceInitializer#initiate_references_keeper"]]
    refs --> teardown{"U2: Teardown candidates<br/>of the type?"}
    teardown -- yes --> all_ids["U2: Take the ids<br/>of all of them"]
    teardown -- no --> known{"U2: Resource ids<br/>of the type?"}
    known -- no --> skip_id(["Skip: Can't find ID of<br/>resource TYPE for UPDATE"])
    known -- yes --> first_ids["U2: Take the first 10"]
    all_ids --> loop_a@{ shape: notch-pent, label: "U3: Loop A, for each<br/>id, duplicates dropped" }
    first_ids --> loop_a
    loop_a --> bodies["U3: Take the demodata<br/>bodies of the type"]
    bodies --> any_body{"U3: Any<br/>body?"}
    any_body -- no --> skip_body(["Skip: No TYPE resource<br/>provided for update test"])
    any_body -- yes --> loop_b@{ shape: notch-pent, label: "U3: Loop B, for each body" }
    loop_b --> rewrite["U3: Rewrite the reference paths with<br/>ids from the keeper, set the id"]
    rewrite --> entry["U3: Add an entry: the id, the body<br/>and its position for the id"]
    entry --> end_b@{ shape: notch-pent, label: "End of loop B" }
    end_b --> end_a@{ shape: notch-pent, label: "End of loop A" }
    end_a --> loop_c@{ shape: notch-pent, label: "U4: Loop C, for each entry" }
    loop_c --> put["U4: PUT [base]/TYPE/id"]
    put --> passes{"U4: Status 200, a higher versionId,<br/>not the first body for the id,<br/>same id as the previous PUT?"}
    passes -- yes --> pass([Pass])
    passes -- no --> remember["U4: Remember the id<br/>and the versionId"]
    remember --> end_c@{ shape: notch-pent, label: "End of loop C" }
    end_c --> fail_version(["Fail: Resource version was not updated<br/>or status was not 200."])
    refs -- host name not found --> fail_tcp(["Fail: Failed to open TCP connection<br/>to HOST:PORT (REASON)"])
    put -- host name not found --> fail_tcp
    refs -- connection refused<br/>or other error --> error([Error])
    put -- connection refused<br/>or other error --> error
    rewrite -- FHIRPath service fails --> error
```

### UPDATE_CREATE test flow

The first step is drawn in [Collect references](create_tests.md#collect-references).

```mermaid
flowchart TD
    start([Start]) --> refs[["N1: Collect references<br/>ReferenceInitializer#initiate_references_keeper"]]
    refs --> pick["N2: Pick the first demodata body<br/>of the type that passes the filter"]
    pick --> found{"N2: Body<br/>found?"}
    found -- no --> skip(["Skip: No TYPE resource<br/>provided for update test"])
    found -- yes --> rewrite["N3: Rewrite the reference paths<br/>with ids from the keeper"]
    rewrite --> new_id["N4: Set the id to<br/>a new random UUID"]
    new_id --> put["N4: PUT [base]/TYPE/UUID"]
    put --> status{"N4: Status<br/>is 201?"}
    status -- no --> fail_status(["Fail: Response status is STATUS.<br/>Expected 201, 200 or<br/>204"])
    status -- yes --> has_body{"N5: Response<br/>has a body?"}
    has_body -- yes --> store["N5: Add the resource to the teardown<br/>candidates and its id to the resource ids"]
    has_body -- no --> pass([Pass])
    store --> pass
    refs -- host name not found --> fail_tcp(["Fail: Failed to open TCP connection<br/>to HOST:PORT (REASON)"])
    put -- host name not found --> fail_tcp
    refs -- connection refused<br/>or other error --> error([Error])
    put -- connection refused<br/>or other error --> error
    pick -- FHIRPath service fails --> error
    rewrite -- FHIRPath service fails --> error
```

### Data the tests read and write

The generator adds a group's UPDATE test before its UPDATE_CREATE test, so the diagram shows them in that order.

```mermaid
flowchart TD
    start([Start]) --> refs_update[["U1: Collect references<br/>ReferenceInitializer#initiate_references_keeper"]]
    search_types[/"resource_types_to_search<br/>demodata.yml"/] --> refs_update
    refs_update --> keeper[/"TYPE to list of ids<br/>keeper, one per server URL"/]
    refs_update --> ids["U2: Pick the ids"]
    teardown[/"teardown_candidates<br/>scratch, from earlier tests"/] --> ids
    resource_ids[/"resource_ids<br/>scratch, from demodata.yml"/] --> ids
    ids --> build["U3: Build the bodies"]
    bodies[/"resource_body_list<br/>scratch, from demodata.yml"/] --> build
    profile[/"profile_url<br/>metadata.yml"/] --> build
    keeper --> build
    references[/"references<br/>metadata.yml"/] --> build
    build --> send_update["U4: Send and check"]
    send_update --> refs_create[["N1: Collect references<br/>ReferenceInitializer#initiate_references_keeper"]]
    search_types --> refs_create
    mapping[/"references_mapping_input<br/>test input"/] --> refs_create
    refs_create --> keeper
    refs_create --> pick["N2: Pick a body"]
    bodies --> pick
    profile --> pick
    filter[/"resources_to_create_filter<br/>config, baked into the test"/] --> pick
    pick --> rewrite["N3: Rewrite references"]
    keeper --> rewrite
    references --> rewrite
    rewrite --> send_create["N4: Send and check"]
    send_create --> register["N5: Register the<br/>created resource"]
    register --> stored[/"teardown_candidates, resource_ids<br/>scratch"/]
    register --> finish([End])
```
