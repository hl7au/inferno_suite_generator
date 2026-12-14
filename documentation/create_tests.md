# create_tests: how CREATE interaction tests are generated and run

This page is for developers who configure this generator for an IG, or who debug a CREATE test that skips, fails or ends in error. After reading it you can tell which body a CREATE test sends, change that body through the config, and trace a result back to its cause.

To generate the tests you need a generator config and an IG package whose CapabilityStatement declares the create interaction. To run them you need the FHIR server under test and the FHIRPath service at the address in the FHIRPATH_URL environment variable. The tests call that service to apply the filter and to check which reference paths a body has.

- To change what is sent, go to [Configuration](#configuration).
- To look up a message, go to [Skips, failures and errors](#skips-failures-and-errors).

Source files:

Generation

- [lib/inferno_suite_generator.rb](../lib/inferno_suite_generator.rb) (Generator#generate, Generator#generate_create_tests)
- [lib/inferno_suite_generator/generators/create_test_generator.rb](../lib/inferno_suite_generator/generators/create_test_generator.rb) (CreateTestGenerator)
- [lib/inferno_suite_generator/generators/basic_test_generator.rb](../lib/inferno_suite_generator/generators/basic_test_generator.rb) (BasicTestGenerator)
- [lib/inferno_suite_generator/templates/create.rb.erb](../lib/inferno_suite_generator/templates/create.rb.erb) (the generated test template)
- [lib/inferno_suite_generator/utils/generator_constants.rb](../lib/inferno_suite_generator/utils/generator_constants.rb) (TEMPLATE_TYPES, CLASS_NAME_SUFFIXES, TEST_ID_SUFFIXES, TEMPLATE_FILES_MAP)
- [lib/inferno_suite_generator/core/config/generators.rb](../lib/inferno_suite_generator/core/config/generators.rb) (GeneratorConfigKeeper#exclude_resource?, GeneratorConfigKeeper#create_test_input_data)
- [lib/inferno_suite_generator/core/config/getters.rb](../lib/inferno_suite_generator/core/config/getters.rb) (GeneratorConfigKeeper#resource_to_create_filter, GeneratorConfigKeeper#create_resource_overrides)
- [lib/inferno_suite_generator/core/config/utils.rb](../lib/inferno_suite_generator/core/config/utils.rb) (resolve_value)
- [lib/inferno_suite_generator/extractors/group_metadata_extractor.rb](../lib/inferno_suite_generator/extractors/group_metadata_extractor.rb) (the references list written to metadata.yml)
- [lib/inferno_suite_generator/extractors/ig_demodata_extractor.rb](../lib/inferno_suite_generator/extractors/ig_demodata_extractor.rb) (resource_types_to_search in demodata.yml)

Runtime

- [lib/inferno_suite_generator/test_modules/create_test.rb](../lib/inferno_suite_generator/test_modules/create_test.rb) (CreateTest, the module every generated CREATE test includes)
- [lib/inferno_suite_generator/test_modules/basic_test.rb](../lib/inferno_suite_generator/test_modules/basic_test.rb) (BasicTest#resource_payload_for_input, BasicTest#register_teardown_candidate, BasicTest#register_resource_id)
- [lib/inferno_suite_generator/utils/reference_initializer.rb](../lib/inferno_suite_generator/utils/reference_initializer.rb) (ReferenceInitializer#initiate_references_keeper)
- [lib/inferno_suite_generator/utils/references_keeper.rb](../lib/inferno_suite_generator/utils/references_keeper.rb) (ReferencesKeeper)
- [lib/inferno_suite_generator/utils/create_test_helpers.rb](../lib/inferno_suite_generator/utils/create_test_helpers.rb) (CreateTestHelpers#update_resource_by_references)
- [lib/inferno_suite_generator/utils/set_by_path.rb](../lib/inferno_suite_generator/utils/set_by_path.rb) (SetByPath.set_by_path, SetByPath.multi_set_by_path)
- [lib/inferno_suite_generator/utils/dynamic_value_resolver.rb](../lib/inferno_suite_generator/utils/dynamic_value_resolver.rb) (DynamicValueResolver#resolve_dynamic_values)

Tests

- [test/create_test_apply_overrides_test.rb](../test/create_test_apply_overrides_test.rb)
- [test/create_test_initiate_references_keeper_test.rb](../test/create_test_initiate_references_keeper_test.rb)
- [test/create_test_update_resource_by_references_test.rb](../test/create_test_update_resource_by_references_test.rb)
- [test/set_by_path_test.rb](../test/set_by_path_test.rb)
- [test/dynamic_value_resolver_test.rb](../test/dynamic_value_resolver_test.rb)

Run one of them from the repo root with `bundle exec ruby -Ilib -Itest test/create_test_apply_overrides_test.rb`, or all tests with `bundle exec rake test`.

---

## 1. What

```ruby
def generate_create_tests
  CreateTestGenerator.generate(ig_metadata, base_output_dir, ig_resources)
end
```

A CREATE test checks that a FHIR server accepts a new resource through the create interaction (`POST [base]/RESOURCE_TYPE`). The work is split in two:

- Generation (this gem, once per IG). generate_create_tests writes one Inferno test file per group whose CapabilityStatement entry declares the create interaction. The file goes to BASE_OUTPUT_DIR/PROFILE_IDENTIFIER/, for example patient/patient_create_test.rb. It holds a class such as PatientCreateTest that inherits from Inferno::Test and includes InfernoSuiteGenerator::CreateTest. The test is also appended to the group's GroupMetadata#tests list.
- Runtime (Inferno, every test run). The generated class calls CreateTest#perform_create_test. It picks a resource body from demodata.yml, fills its references with ids that exist on the server, applies config overrides, sends it with fhir_create and checks the response.

The generated file carries no resource body. It only carries the per-group settings: the resource type, the FHIRPath filter, the override map and, when the group has references, a references_mapping_input input.

## Configuration

Two config keys shape a CREATE test. You can set each one per profile (configs.profiles.PROFILE_URL) or per resource type (configs.resources.RESOURCE_TYPE). If both are set, resolve_value uses the profile value.

| Config key | Getter | Default | Effect |
|------------|--------|---------|--------|
| resources_to_create_filter | GeneratorConfigKeeper#resource_to_create_filter (note: singular method, plural key) | nil | FHIRPath expression. Only demodata bodies for which it returns a non-empty result can be sent. |
| create_resource_overrides | GeneratorConfigKeeper#create_resource_overrides | {} | Map of path to value set on the body just before sending. Values may contain `${Time.now}` or `${DateTime.now}`. |

The skip flags (skip_generation or skip, see [Step G1](#step-g1-loop-over-groups-and-skip)) also apply, as for every other test type.

The generator writes both values into the test file, so a config change has no effect until you generate again. **Generating again overwrites the test files, metadata.yml and demodata.yml**, so save any edits you made to them by hand first. Then run the generator from the root of your test kit, with the path to your config, as in the [README](../README.md#minimal-ruby-usage-example):

```ruby
require "inferno_suite_generator"

InfernoSuiteGenerator::Generator.generate(["config/your_suite_config.json"])
```

### resources_to_create_filter

This filter sends only MedicationStatement bodies that use a CodeableConcept for the medication:

```json
"configs": {
  "resources": {
    "MedicationStatement": {
      "resources_to_create_filter": "MedicationStatement.medication.ofType(CodeableConcept)"
    }
  }
}
```

Three kinds of expression do not work as a filter:

| Expression | What happens | Write instead |
|------------|--------------|---------------|
| Ends in a boolean, such as `.exists()` or `status = 'active'` | Every body passes. The service returns one boolean, and a list that holds `false` is still non-empty. | A path, or `TYPE.where(CONDITION)` |
| Uses the JSON name of a choice element, such as `medicationCodeableConcept` | The path is always empty, so no body passes and the test skips. | The FHIRPath name, `medication.ofType(CodeableConcept)` |
| Contains a single quote, such as `Patient.where(gender = 'male')` | The generated test file has a Ruby syntax error, because the template puts the expression between single quotes. | Escape the quotes in the JSON: `"Patient.where(gender = \\'male\\')"` |

[config.example2.json](../config.example2.json) sets `MedicationStatement.medicationCodeableConcept.exists()` for MedicationStatement. It makes the first two mistakes at once: it always returns `false`, so every body passes.

### create_resource_overrides

From [config.example.json](../config.example.json):

```json
"configs": {
  "profiles": {
    "http://hl7.org.au/fhir/core/StructureDefinition/au-core-medicationstatement": {
      "create_resource_overrides": {
        "dateAsserted": "${Time.now}"
      }
    }
  }
}
```

Paths may start with the resource type and use indexes (`name[0].family`). Two kinds of path lose data without a message:

- If the path has a choice element, use its concrete name, for example `medicationReference`. An override on `medication[x]` is dropped, because FHIR.from_contents ignores the unknown key.
- If the path goes through a list, give the index, for example `note[0].text`. Without it, `note.text` replaces the whole note list with one new entry.

## 2. Why

- Bodies stay out of the generated code. They come from demodata.yml (resource_body_list, written by extract_demodata), so you can change the example data without generating again. The next generation overwrites demodata.yml.
- References must point at real server resources. An example body from the IG says, for example, `"subject": {"reference": "Patient/example"}`. That id rarely exists on the server under test, so the POST would fail on referential integrity. The test first collects real ids (from a search on the server and from the references_mapping_input input) and rewrites the reference paths the IG profile declares. Step R3 lists the paths it does not rewrite.
- Overrides cover server rules that example data breaks, such as a dateAsserted that must not be in the past. `${Time.now}` is resolved when the test runs, not when it is generated.
- The filter covers servers that support only some shapes of a resource, for example a MedicationStatement with medicationCodeableConcept but not medicationReference. See [Configuration](#configuration) for expressions that work.
- The created resource feeds later tests. The resource goes to scratch[:teardown_candidates] and its id to scratch[:resource_ids], which UpdateTest ([update_tests.md](update_tests.md)) and PatchTest read through BasicTest#available_resource_id_list. UpdateTest also reuses CreateTestHelpers and ReferenceInitializer for its own reference rewriting.

## 3. How (step by step)

### Generation

#### Step G0: Entry point

1. Generator#generate calls generate_create_tests after generate_reference_resolution_tests and before generate_update_tests and generate_groups.
2. Generator#generate_create_tests calls CreateTestGenerator.generate(ig_metadata, base_output_dir, ig_resources).

#### Step G1: Loop over groups and skip

CreateTestGenerator.generate walks ig_metadata.groups and skips a group when either rule holds:

1. Config skip: Registry.get(:config_keeper).exclude_resource?(group.profile_url, group.resource) is truthy. It checks skip_generation, then skip, under configs.profiles.PROFILE_URL and configs.resources.RESOURCE_TYPE.
2. No create interaction: CreateTestGenerator.create_interaction(group) finds no entry in group.interactions with code "create". The expectation (SHALL, SHOULD, MAY) does not matter; any declared create gets a test.

A skipped group gets no file and no tests entry. Otherwise CreateTestGenerator.new(group, base_output_dir, ig_metadata, ig_resources).generate runs.

#### Step G2: Render create.rb.erb

template_type is TEMPLATE_TYPES[:CREATE] ("create"), so BasicTestGenerator#template reads templates/create.rb.erb and BasicTestGenerator#output renders it with ERB against the generator instance. The template calls:

| Template value | Method | Result |
|----------------|--------|--------|
| outer module | BasicTestGenerator#suite_module_name | suite.title without spaces plus "TestKit" |
| inner module | BasicTestGenerator#module_name | ig_module_name_prefix plus reformatted_version.upcase |
| class | BasicTestGenerator#class_name | upper camel profile name plus "CreateTest" |
| title, description | CreateTestGenerator#conformance_expectation | :expectation of the create interaction |
| resource_type | BasicTestGenerator#resource_type | group_metadata.resource |
| references_mapping_input | CreateTestGenerator#references_mapping_should_be_shown? | declared only if group_metadata.references is present |
| id | BasicTestGenerator#test_id | IG_TEST_ID_PREFIX_VERSION_PROFILE_IDENTIFIER_create_test |
| resource_to_create_filter | CreateTestGenerator#resource_to_create_filter | the FHIRPath string between single quotes, not escaped, or nil |
| create_resource_overrides | CreateTestGenerator#create_resource_overrides | a Ruby hash literal, or {} |

The rendered class also defines self.demodata (loads demodata.yml from the parent folder), self.metadata (loads metadata.yml from its own folder), references_keeper (ReferencesKeeper.get_or_create_instance(url)) and a run block that calls perform_create_test.

Two things in this code do not do what they look like:

- create_input_data is not rendered. CreateTestGenerator#create_input_data, its private helpers read_input_data and build_input_data, and GeneratorConfigKeeper#create_test_input_data build a "GROUP_data" JSON input, but create.rb.erb never calls them. The only input a generated CREATE test declares is references_mapping_input, and only when the group has references.
- The template assigns `@rerefences_keeper` (typo) and does not memoise with `||=`, unlike [update.rb.erb](../lib/inferno_suite_generator/templates/update.rb.erb). It works because ReferencesKeeper.get_or_create_instance always returns the same keeper for a URL.

#### Step G3: Write the file and register the test

BasicTestGenerator#generate:

1. FileUtils.mkdir_p(BASE_OUTPUT_DIR/PROFILE_IDENTIFIER).
2. File.write of class_name.underscore plus ".rb". This overwrites an existing file, including edits made by hand.
3. group_metadata.add_test(id: test_id, file_name:, kind: "create"). GroupGenerator later turns this entry into a require_relative and a `test from:` line in the group file.

### Runtime

Everything below runs inside the generated test's run block. `resource`, `url`, `scratch`, `fhir_create`, `fhir_search` and the assert helpers come from Inferno.

#### Step R0: Entry point

CreateTest#perform_create_test calls prepare_resource_for_create, then send_create_and_register with the result.

#### Step R1: Collect references (ReferenceInitializer#initiate_references_keeper)

The keeper is one ReferencesKeeper per server URL. Its references hash maps a resource type to a list of ids. Keepers live in the class-level ReferencesKeeper.entities list and nothing in the gem calls ReferencesKeeper.destroy_instance, so a keeper lasts for the whole Ruby process, across tests and across test sessions against the same URL.

**If you change references_mapping_input after a test has filled the keeper, restart the Inferno process that runs the tests.** In a test kit that uses Sidekiq, that is the worker, not the web server. Until then the new value is ignored without a message.

1. If the keeper already holds any references, return. The first CREATE or UPDATE test against a URL that collects at least one id fills it, and every later test and test session against that URL reuses those ids without a server search. While the keeper stays empty (no search results and no mapping), each test tries again.
2. add_references_from_server:
   1. fhir_get_capability_statement, then CapabilityStatementDecorator#get_resources_by_interaction("search-type") lists the types the server can search. The response is not checked first: if it is not a CapabilityStatement, the call to rest raises NoMethodError and the test ends in error.
   2. demodata.resource_types_to_search is filtered to those types. That list is set by IGDemodataExtractor from ig_metadata.resource_types_for_references, unless demodata already had one.
   3. For each type, fhir_search(RESOURCE_TYPE), drop that request from the request log (delete_last_request), turn the response into a Bundle (FHIRSearchResponse#to_bundle).
   4. A Bundle that is missing, has no entry, or is empty is logged with info and skipped.
   5. ReferencesKeeper#add_references_from_bundle stores "TYPE/id" for every entry.
3. If references_mapping_input is present, ReferencesKeeper#add_references_from_input parses it as a JSON array of "TYPE/id" strings and appends them. Invalid JSON raises JSON::ParserError, which is not rescued, so the test ends in error. The ids from step 2 are already in the keeper by then, so later tests skip this step and do not report the invalid input. Groups without references do not declare the input, and ReferenceInitializer's default method returns nil.

ReferencesKeeper#references_for_resource_type returns the list reversed, so ids added last (the user's mapping) are used first.

A connection failure on `GET [base]/metadata` or `GET [base]/TYPE` ends the test. Inferno's tcp_exception_handler turns only a SocketError or Faraday::ConnectionFailed whose message contains "Failed to open TCP" into an assertion failure:

- The host name in the server URL cannot be resolved: the test fails with "Failed to open TCP connection to HOST:PORT (REASON)".
- The connection is refused (Errno::ECONNREFUSED: the server is down or the port is wrong), or any other connection error: the error is not rescued and the test ends in error. For a refused connection the message is "Error: Failed to open TCP connection to HOST:PORT (Connection refused ...)".

#### Step R2: Pick a body (BasicTest#resource_payload_for_input)

1. BasicTest#resource_body_by_resource_type(resource_type) takes resource_body_list[RESOURCE_TYPE] from scratch, which starts as demodata.resource_body_list.
   - No bodies of the type: warning "No TYPE resources appear to be available." and an empty list.
   - Bodies whose meta.profile includes metadata.profile_url are kept. If none match, the test logs the warning "No TYPE resources appear to be available with profile PROFILE_URL" and uses all bodies of the type.
2. The first body that passes BasicTest#filter_resource_payload_for_input is taken. Without resources_to_create_filter every body passes; with it, evaluate_fhirpath must return a non-empty result. A result of `false` counts as non-empty (see [Configuration](#resources_to_create_filter)).
3. No body left: `skip "No TYPE resource provided for create test"` (CreateTest#skip_message), for example "No Patient resource provided for create test".
4. BasicTest#parse_fhir_resource builds a FHIR model. It turns an exception into a skip with "Can't create resource from provided data: MESSAGE", but FHIR.from_contents does not raise for a body with an unknown resourceType. It returns nil, and the test then ends in error. This can happen only if demodata.yml was edited by hand, because the extractor groups bodies by their own resourceType.

#### Step R3: Rewrite references (CreateTestHelpers#update_resource_by_references)

1. metadata.references is the group's list of `{path, profiles, resource_types}` from metadata.yml. GroupMetadataExtractor#references adds an entry for each profile element whose first type is Reference, so an element that lists another type first is not in it. resource_types is left out when none of the target profiles is in the loaded IG package.
2. Only paths for which evaluate_fhirpath returns a result on the body are used. A choice path such as `medication[x]` is checked as `medicationReference`. The FHIRPath service does not know that name and returns nothing, so **references in choice elements are not rewritten** and keep the id from the IG example. The unit tests do not show this, because they replace evaluate_fhirpath with a JsonPath lookup.
3. For each path, the first of its resource_types is taken and the keeper's first id for that type. No resource_types or no id: the path is left as it is.
4. SetByPath.multi_set_by_path writes `{"reference" => "TYPE/id"}` at each path and FHIR.from_contents rebuilds the model. For a choice path that reached this step it would use the concrete key, for example medicationReference. The whole value at the path is replaced:
   - Other fields of the old Reference, such as display or identifier, are dropped.
   - A list of references, such as Observation.performer, becomes a list with one Reference.
   - A list on the way to the reference also becomes a list with one entry that holds only the new reference. Encounter.participant.individual, for example, loses the other participants and the type of the first one.

#### Step R4: Apply overrides (CreateTest#apply_create_overrides)

1. Empty create_resource_overrides: the body is returned unchanged.
2. Otherwise, for each path and value, DynamicValueResolver#resolve_dynamic_values replaces `${Time.now}` with today's date (YYYY-MM-DD) and `${DateTime.now}` with the current timestamp. Unknown tokens are left as is; the warning goes to the Inferno process's stderr through Kernel#warn, not into the test result.
3. SetByPath.set_by_path writes the resolved value at the path. Choice segments are not resolved here: apply_create_overrides passes no datatype, so `medication[x]` is written as a literal "medication[x]" key. [Configuration](#create_resource_overrides) lists the path rules.
4. FHIR.from_contents rebuilds the model and drops keys that are not elements of the resource.

#### Step R5: Send and check (CreateTest#send_create_and_register)

1. fhir_create(resource) posts the body. From this call on, `resource` in the helpers below is Inferno's response resource, not the body that was sent. A connection failure ends the test as in [Step R1](#step-r1-collect-references-referenceinitializerinitiate_references_keeper): a host name that cannot be resolved fails it, a refused connection or any other connection error ends it in error.
2. assert_response_status(201) (EXPECTED_CREATE_STATUS). Any other status fails the test.
3. assert_resource_type(resource_type). The response body must be the same resource type.
4. CreateTest#ensure_id_present asserts the response resource has an id, failing with "Expected server to return an id for created TYPE."
5. BasicTest#register_teardown_candidate appends the response resource to scratch[:teardown_candidates] unless "TYPE/id" is already there.
6. BasicTest#register_resource_id appends the id to scratch[:resource_ids][TYPE] unless it is already there.

The test passes when all of the above hold.

## Skips, failures and errors

| Result | Message | Cause | Fix |
|--------|---------|-------|-----|
| skip | No TYPE resource provided for create test | demodata.yml has no body of the type, or resources_to_create_filter rejects them all. With no body at all, the warning "No TYPE resources appear to be available." is logged too. | Add an example of the type to the IG package, or correct the [filter](#resources_to_create_filter), then generate again. |
| fail | Unexpected response status: expected 201, but received STATUS | The server rejected the body, or answered a create with another status. | Read the response in the request log. If a value is refused, set it with [create_resource_overrides](#create_resource_overrides). If a reference does not exist on the server and Step R3 does not rewrite its path, override it too, for example `"medicationReference.reference": "Medication/EXISTING_ID"` with an id from your server. Pair that override with a filter such as `MedicationStatement.medication.ofType(Reference)`, because the override adds medicationReference to every body. |
| fail | Failed to open TCP connection to HOST:PORT (REASON) | The host name in the server URL cannot be resolved (Steps R1 and R5). | Check the server URL. |
| error | Error: Failed to open TCP connection to HOST:PORT (Connection refused ...) | The server refused the connection: it is not running or the port is wrong (Steps R1 and R5). Any other connection error also ends the test in error. | Start the server, or correct the port in the server URL. |
| fail | Unexpected resource type: expected TYPE, but received OTHER_TYPE | The response body is another resource, for example an OperationOutcome. | Fix the server: the create response must hold the created resource. |
| fail | Expected server to return an id for created TYPE. | The response resource has no id. | Fix the server: the create response must hold the new resource with its id. |
| error | Error: unexpected token ... or Error: unexpected character ... (the text of a JSON::ParserError) | references_mapping_input is not valid JSON. | Enter a JSON array of strings, for example `["Patient/patient_id1", "Medication/medication_id1"]`, and restart the Inferno process. Without the restart the corrected value is ignored if the server search found any ids. |
| any | none: the body holds other ids than references_mapping_input | An earlier test already filled the ReferencesKeeper for this URL (Step R1). | Restart the Inferno process. |
| suite does not load | Ruby syntax error in PROFILE_create_test.rb | resources_to_create_filter contains a single quote that is not escaped. | Escape it as shown in [resources_to_create_filter](#resources_to_create_filter), then generate again. |
| error | ``Error: undefined method `rest' for ...`` | `GET [base]/metadata` did not return a CapabilityStatement. | Check the server URL and its metadata endpoint. |
| error | Connection failed to evaluator at URL. | The FHIRPath service is not running or FHIRPATH_URL is wrong. | Start the service, or correct FHIRPATH_URL. |
| error | FHIRPath service call failed. Review Messages tab for more information. | The FHIRPath service answered with a status other than 2xx. | Read the status and body in the Messages tab, then check the syntax of resources_to_create_filter. |

## 4. Diagrams

### Generation flow

```mermaid
flowchart TD
    start([Start]) --> loop_a@{ shape: notch-pent, label: "G1: Loop A, for each<br/>group in the IG" }
    loop_a --> skip{"G1: Config skips<br/>the group?"}
    skip -- no --> create{"G1: Group declares<br/>the create interaction?"}
    create -- yes --> render["G2: Render the test<br/>from create.rb.erb"]
    render --> file@{ shape: doc, label: "G3: Test file, written<br/>over any old one" }
    file --> register["G3: Register the test<br/>on the group"]
    register --> end_a@{ shape: notch-pent, label: "End of loop A" }
    skip -- yes --> end_a
    create -- no --> end_a
    end_a --> finish([End])
```

The schemes in this document use the symbols of ISO 5807:1985. A parallelogram is data, a rectangle with a wavy bottom is a file that gets written, a rectangle is a process, a rectangle with double sides is a process described elsewhere, a rhombus is a decision, and a rectangle with cut top corners starts or ends a loop.

### Runtime flow

The first step is drawn in [Collect references](#collect-references).

```mermaid
flowchart TD
    start([Start]) --> refs[["R1: Collect references<br/>ReferenceInitializer#initiate_references_keeper"]]
    refs --> pick["R2: Pick the first demodata body<br/>of the type that passes the filter"]
    pick --> found{"R2: Body<br/>found?"}
    found -- no --> skip(["Skip: No TYPE resource<br/>provided for create test"])
    found -- yes --> rewrite["R3: Rewrite the reference paths<br/>with ids from the keeper"]
    rewrite --> overrides["R4: Apply the overrides<br/>from the config"]
    overrides --> post["R5: POST [base]/TYPE"]
    post --> status{"R5: Status<br/>is 201?"}
    status -- no --> fail_status(["Fail: Unexpected response status:<br/>expected 201, but received STATUS"])
    status -- yes --> type{"R5: Response is<br/>a TYPE resource?"}
    type -- no --> fail_type(["Fail: Unexpected resource type:<br/>expected TYPE, but received OTHER_TYPE"])
    type -- yes --> id{"R5: Response<br/>has an id?"}
    id -- no --> fail_id(["Fail: Expected server to return<br/>an id for created TYPE."])
    id -- yes --> store["R5: Add the resource to the teardown<br/>candidates and its id to the resource ids"]
    store --> pass([Pass])
    refs -- host name not found --> fail_tcp(["Fail: Failed to open TCP connection<br/>to HOST:PORT (REASON)"])
    post -- host name not found --> fail_tcp
    refs -- connection refused<br/>or other error --> error([Error])
    post -- connection refused<br/>or other error --> error
    pick -- FHIRPath service fails --> error
    rewrite -- FHIRPath service fails --> error
```

### Collect references

Step R1 in full. A keeper is shared by every test against the same server URL.

```mermaid
flowchart TD
    start([Start]) --> filled{"R1: Keeper already<br/>holds references?"}
    filled -- yes --> finish([End])
    filled -- no --> metadata["R1: GET [base]/metadata"]
    metadata --> capability{"R1: Response is a<br/>CapabilityStatement?"}
    metadata -- host name not found --> fail_tcp(["Fail: Failed to open TCP connection<br/>to HOST:PORT (REASON)"])
    metadata -- connection refused<br/>or other error --> error([Error])
    capability -- no --> error
    capability -- yes --> types["R1: Keep the demodata types to search<br/>that the server can search"]
    types --> loop_a@{ shape: notch-pent, label: "R1: Loop A, for each<br/>type kept" }
    loop_a --> search["R1: GET [base]/TYPE"]
    search --> entries{"R1: Bundle with<br/>entries?"}
    search -- host name not found --> fail_tcp
    search -- connection refused<br/>or other error --> error
    entries -- yes --> keep["R1: Store TYPE/id of<br/>each entry in the keeper"]
    keep --> end_a@{ shape: notch-pent, label: "End of loop A" }
    entries -- no --> log["R1: Log it,<br/>skip the type"]
    log --> end_a
    end_a --> mapping{"R1: Mapping<br/>input given?"}
    mapping -- no --> finish
    mapping -- yes --> json{"R1: Mapping is<br/>valid JSON?"}
    json -- yes --> add["R1: Append its TYPE/id<br/>strings to the keeper"]
    json -- no --> error
    add --> finish
```

### Data the test reads

```mermaid
flowchart TD
    start([Start]) --> refs[["R1: Collect references<br/>ReferenceInitializer#initiate_references_keeper"]]
    search_types[/"resource_types_to_search<br/>demodata.yml"/] --> refs
    mapping[/"references_mapping_input<br/>test input"/] --> refs
    refs --> keeper[/"TYPE to list of ids<br/>keeper, one per server URL"/]
    refs --> pick["R2: Pick a body"]
    bodies[/"resource_body_list<br/>scratch, from demodata.yml"/] --> pick
    profile[/"profile_url<br/>metadata.yml"/] --> pick
    filter[/"resources_to_create_filter<br/>config, baked into the test"/] --> pick
    pick --> rewrite["R3: Rewrite references"]
    keeper --> rewrite
    references[/"references<br/>metadata.yml"/] --> rewrite
    rewrite --> overrides["R4: Apply overrides"]
    override_map[/"create_resource_overrides<br/>config, baked into the test"/] --> overrides
    overrides --> send["R5: Send and check"]
    ids[/"resource_ids<br/>scratch, from demodata.yml"/] --> send
    send --> stored[/"teardown_candidates, resource_ids<br/>scratch"/]
    send --> finish([End])
```
