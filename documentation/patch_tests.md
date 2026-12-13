# patch_tests: how PATCH interaction tests are generated and run

This page is for developers who configure this generator for an IG, or who debug a PATCH test that skips, fails or ends in error. After reading it you can tell which bodies and ids a PATCH test uses, supply your own bodies, and trace a result back to its cause.

**With fhir_client 6.2.0, the version in Gemfile.lock, no generated PATCH test can pass.** A test that has a body and an id ends in error with ``undefined method `each' for an instance of String`` before it sends a request ([Step R5](#step-r5-send-patch-requests-until-one-succeeds-patchtestfhir_fhirpath_patch_json)). No config or input avoids this; fhir_fhirpath_patch_json has to change.

To generate the tests you need a generator config and an IG package whose CapabilityStatement declares the patch interaction. For a test to have a body, the IG also needs an example Bundle with a PATCH entry for the resource type, or you enter one in the [extra_bundle](#extra_bundle) input. To run the tests you need the FHIR server under test.

- To change what is generated or sent, go to [Configuration and inputs](#configuration-and-inputs).
- To look up a message, go to [Skips, failures and errors](#skips-failures-and-errors).

Source files:

Generation

- [lib/inferno_suite_generator.rb](../lib/inferno_suite_generator.rb) (Generator#generate, Generator#extract_demodata, Generator#generate_patch_tests, Generator#generate_questionnaire_usage)
- [lib/inferno_suite_generator/generators/patch_test_generator.rb](../lib/inferno_suite_generator/generators/patch_test_generator.rb) (PatchTestGenerator, PatchTestGenerator.generate, PatchTestGenerator.skip_generate?, PATCH_TEST_TYPES)
- [lib/inferno_suite_generator/utils/patch_test_generator_helpers.rb](../lib/inferno_suite_generator/utils/patch_test_generator_helpers.rb) (PatchTestGeneratorHelpers)
- [lib/inferno_suite_generator/generators/basic_test_generator.rb](../lib/inferno_suite_generator/generators/basic_test_generator.rb) (BasicTestGenerator, BasicTestGenerator#generate)
- [lib/inferno_suite_generator/templates/patch.rb.erb](../lib/inferno_suite_generator/templates/patch.rb.erb) (the generated test template)
- [lib/inferno_suite_generator/utils/generator_constants.rb](../lib/inferno_suite_generator/utils/generator_constants.rb) (TEMPLATE_TYPES, CLASS_NAME_SUFFIXES, TEST_ID_SUFFIXES, TEMPLATE_FILES_MAP)
- [lib/inferno_suite_generator/core/group_metadata.rb](../lib/inferno_suite_generator/core/group_metadata.rb) (GroupMetadata#add_test, GroupMetadata#needs_ids_input?, GroupMetadata#find_test)
- [lib/inferno_suite_generator/core/ig_metadata.rb](../lib/inferno_suite_generator/core/ig_metadata.rb) (IGMetadata#patch_interaction_exists?)
- [lib/inferno_suite_generator/core/config/generators.rb](../lib/inferno_suite_generator/core/config/generators.rb) (GeneratorConfigKeeper#exclude_resource?)
- [lib/inferno_suite_generator/core/config/utils.rb](../lib/inferno_suite_generator/core/config/utils.rb) (resolve_value, resolve_from_constants)
- [lib/inferno_suite_generator/core/config/getters.rb](../lib/inferno_suite_generator/core/config/getters.rb) (GeneratorConfigKeeper#questionnaire_usage_tracing?)
- [lib/inferno_suite_generator/utils/naming.rb](../lib/inferno_suite_generator/utils/naming.rb) (Naming.snake_case_for_profile, Naming.resources_with_multiple_profiles)
- [lib/inferno_suite_generator/extractors/ig_metadata_extractor.rb](../lib/inferno_suite_generator/extractors/ig_metadata_extractor.rb) (register_resources_with_multiple_profiles)
- [lib/inferno_suite_generator/extractors/ig_demodata_extractor.rb](../lib/inferno_suite_generator/extractors/ig_demodata_extractor.rb) (IGDemodataExtractor#add_patch_body_list, which writes patch_body_list to demodata.yml)
- [lib/inferno_suite_generator/decorators/bundle_entry_decorator.rb](../lib/inferno_suite_generator/decorators/bundle_entry_decorator.rb) (BundleEntryDecorator#bundle_entry_patch_data?, BundleEntryDecorator#bundle_entry_patch_parameter?)
- [lib/inferno_suite_generator/decorators/parameters_parameter_decorator.rb](../lib/inferno_suite_generator/decorators/parameters_parameter_decorator.rb) (ParametersParameterDecorator#patchset_data)
- [lib/inferno_suite_generator/templates/group.rb.erb](../lib/inferno_suite_generator/templates/group.rb.erb) (the `test from:` line)
- [lib/inferno_suite_generator/templates/suite.rb.erb](../lib/inferno_suite_generator/templates/suite.rb.erb) (the extra_bundle suite input)

Runtime

- [lib/inferno_suite_generator/test_modules/patch_test.rb](../lib/inferno_suite_generator/test_modules/patch_test.rb) (PatchTest, the module every generated PATCH test includes)
- [lib/inferno_suite_generator/test_modules/basic_test.rb](../lib/inferno_suite_generator/test_modules/basic_test.rb) (BasicTest#patch_body_list, BasicTest#patch_body_list_from_input, BasicTest#get_patch_body_list, BasicTest#patch_body_list_by_patch_type_and_resource_type, BasicTest#available_resource_id_list)
- [lib/inferno_suite_generator/utils/basic_test_helpers.rb](../lib/inferno_suite_generator/utils/basic_test_helpers.rb) (BasicTestHelpers#default_patch_body_list)
- [lib/inferno_suite_generator/core/ig_demodata.rb](../lib/inferno_suite_generator/core/ig_demodata.rb) (IGDemodata, the object loaded from demodata.yml)
- External: inferno_core 1.6.0 and fhir_client 6.2.0, the versions in [Gemfile.lock](../Gemfile.lock). inferno_core gives store_request_and_refresh_token, tcp_exception_handler, fhir_class_from_resource_type, response, skip, info and assert; fhir_client gives FHIR::Client#partial_update and FHIR::Client#patch.

---

## 1. What

```ruby
def generate_patch_tests
  PatchTestGenerator.generate(ig_metadata, base_output_dir, ig_resources)
end
```

A PATCH test checks that a FHIR server applies a FHIRPath Patch to an existing resource through the patch interaction (`PATCH [base]/RESOURCE_TYPE/id` with a Parameters body). The work is split in two:

- Generation (this gem, once per IG). Generator#generate_patch_tests calls PatchTestGenerator.generate, which writes one Inferno test file per group whose CapabilityStatement entry declares the patch interaction. The file goes to BASE_OUTPUT_DIR/PROFILE_IDENTIFIER/, for example patient/patient_fhir_path_json_patch_test.rb, where BASE_OUTPUT_DIR is RESULT_FOLDER/IG_VERSION. It holds a class such as PatientFHIRPathJSONPatchTest that inherits from Inferno::Test and includes InfernoSuiteGenerator::PatchTest. The test is also appended to the group's GroupMetadata#tests list, with the id IG_TEST_ID_PREFIX_VERSION_PROFILE_IDENTIFIER_fhirpath_json_patch_test.
- Runtime (Inferno, every test run). The generated class calls PatchTest#perform_fhirpath_patch_json_test. It takes FHIRPath Patch Parameters bodies for the test's resource type (from demodata.yml or the extra_bundle suite input), pairs them with ids of resources that exist on the server, and sends them as PATCH requests until one returns 200 or 204. Then assert_patch_status checks the status of the last request. The response body and its versionId are not checked. No resource is registered in scratch.

The generated file carries no patch body. It only carries the resource type, the executor name and, for some groups, a SNAKE_RESOURCE_TYPE_ids input, for example medication_request_ids.

## Configuration and inputs

Three config entries shape a PATCH test:

| Config entry | Read by | Default | Effect |
|--------------|---------|---------|--------|
| configs.profiles.PROFILE_URL.skip_generation or .skip, configs.resources.RESOURCE_TYPE.skip_generation or .skip | GeneratorConfigKeeper#exclude_resource?, through resolve_value | nil (not skipped) | No PATCH test for the group. |
| constants, key patch_ids.SNAKE_RESOURCE_TYPE | PatchTestGenerator#ids_input_data | "" | Default of the SNAKE_RESOURCE_TYPE_ids input. |
| configs.generic.questionnaire_usage_tracing | GeneratorConfigKeeper#questionnaire_usage_tracing? | false | Lets generate_questionnaire_usage add a description to the PATCH test in the group file. |

The generator writes all three into the generated files, so a config change has no effect until you generate again. **Generating again overwrites the test files, metadata.yml and demodata.yml**, so save any edits you made to them by hand first. Then run the generator from the root of your test kit, with the path to your config, as in the [README](../README.md#minimal-ruby-usage-example):

```ruby
require "inferno_suite_generator"

InfernoSuiteGenerator::Generator.generate(["config/your_suite_config.json"])
```

### skip_generation

From [config.example.json](../config.example.json):

```json
"configs": {
  "resources": {
    "Medication": {
      "skip_generation": true
    }
  }
}
```

This skips every test type for Medication, not only PATCH. The same key works under configs.profiles.PROFILE_URL, and `"skip": true` has the same effect. resolve_value looks under the profile first, then under the resource type, and a found value is also looked up in constants.

### patch_ids.SNAKE_RESOURCE_TYPE

**The PATCH test ignores this value.** It fills the default of the medication_request_ids input, which the template declares when the group has no SHALL create interaction, but perform_fhirpath_patch_json_test takes its ids from available_resource_id_list (Step R3). The input is declared with optional: false, so the constant only saves the tester typing a value that is then ignored.

An illustrative value, because neither example config sets it:

```json
"constants": {
  "patch_ids.medication_request": "medreq-1, medreq-2"
}
```

### extra_bundle

extra_bundle is an optional suite input, "Extra Transaction Bundle" in the Inferno UI. If you leave it blank, the bodies come from demodata.yml. If you fill it in, its PATCH entries replace the bodies from demodata.yml.

**Put PATCH entries for one resource type only in the Bundle, and run only that type's PATCH test.** The PATCH test of any other type ends in error as soon as it reads the entry (Step R1a). Every entry also needs a request, and the first parameter of each PATCH entry needs one of the operation types add, replace, test, move, copy, remove or delete.

This Bundle gives the Patient PATCH test one body:

```json
{
  "resourceType": "Bundle",
  "type": "transaction",
  "entry": [
    {
      "request": { "method": "PATCH", "url": "Patient/1" },
      "resource": {
        "resourceType": "Parameters",
        "parameter": [
          {
            "name": "operation",
            "part": [
              { "name": "type", "valueCode": "replace" },
              { "name": "path", "valueString": "Patient.birthDate" },
              { "name": "value", "valueDate": "1930-01-01" }
            ]
          }
        ]
      }
    }
  ]
}
```

The test reads only the resource type from request.url. The ids it sends the body to come from Step R3, so the id in the URL is not used.

## 2. Why

- Patch bodies stay out of the generated code. They come from demodata.yml (patch_body_list, written by IGDemodataExtractor#add_patch_body_list during extract_demodata) or from the extra_bundle suite input, so you can change them without generating again. The next generation overwrites demodata.yml. Commit ffe6ed4 moved payload loading to BasicTest#patch_body_list and removed the patch_data method from patch.rb.erb.
- Only FHIRPathJSON is generated. PATCH_TEST_TYPES is %w[FHIRPathJSON]; the full list XML, JSON, FHIRPathXML, FHIRPathJSON is kept as a comment above it. Commit a545637 cut the options down to JSON, and commit 2a59d20 switched to FHIRPathJSON when perform_fhirpath_patch_json_test was implemented. See [Not generated / not implemented](#not-generated--not-implemented).
- ig_resources is passed although the file holds no patch body. PatchTestGeneratorHelpers still finds a PATCH entry in the IG's transaction Bundles and builds the patch data from it, because current_test_data builds every patch type at once. The template stopped rendering that data in ffe6ed4, but the lookup still runs during rendering, so it can still raise (Step G3).
- The SNAKE_RESOURCE_TYPE_ids input exists only for some groups. GroupMetadata#needs_ids_input? is true when the group has no create interaction with expectation SHALL. The runtime does not use the input (see [patch_ids](#patch_idssnake_resource_type)).
- Only the response status is checked. The client asked for the test to ignore versionId. A server may answer a successful PATCH with 204 and no body, or with a body whose meta.versionId does not change, so the status is the only signal the test relies on. Earlier versions of the method required two consecutive requests on the same id and a strictly higher versionId on the second one (commits 05d07a4 and a3c270e). Commit 61c3278 (#33) removed that rule. The method now uses the same assert_patch_status as perform_json_patch_test, so both 200 (SUCCESS) and 204 (SUCCESS_NO_CONTENT) pass.
- Several id and body pairs are tried. A PATCH body from the IG may not apply to every example resource on the server, and an id may not exist there. The loop keeps trying until one pair succeeds, then stops with break. Commit fd7fd2e added the uniq on the ids, so a duplicated id does not get a second set of requests, together with the early break.
- At most ten bodies and ten demo ids. patchsets[0..9] and existing_demo_resources[0..9] cap the requests at 100 when demo ids are used. Ids from teardown_candidates are not capped.
- fhir_fhirpath_patch_json exists because inferno_core's fhir_patch sends a JSON Patch, not a FHIRPath Patch Parameters resource. Commit 2a59d20 wrote it to send the Parameters body as application/fhir+json: it built headers from fhir_client.fhir_headers and passed them to fhir_client.send(:patch, path, body, headers). Commit 212ef23 switched to partial_update and left the header code in place, so the Content-Type and Accept headers are now built and never sent, and the call raises NoMethodError (Step R5).

## 3. How (step by step)

### Generation

#### Step G0: Data extraction (before any test generator)

1. Generator#generate runs load_ig_package, extract_metadata and extract_demodata first.
2. extract_metadata calls register_resources_with_multiple_profiles. It registers the resource types that have more than one profile in the IG's CapabilityStatement. Naming.resources_with_multiple_profiles reads that list from the Registry, so it comes from the IG, not from a fixed list. It decides the PROFILE_IDENTIFIER used below: resource.underscore for a type with one profile, the group name without the test id prefix otherwise.
3. extract_demodata calls IGDemodataExtractor#extract, which calls add_patch_body_list:
   1. bundle_patch_entries takes the entries of every Bundle in the IG whose request method is PATCH (BundleEntryDecorator#bundle_entry_patch_data?). Entries with no request are left out.
   2. The resource type of an entry is the first segment of request.url.
   3. For each entry, update_result (`lib/inferno_suite_generator/extractors/ig_demodata_extractor.rb:119-124`) appends entry.resource.source_hash to patch_body_list[:FHIRPATHPatchJson][TYPE], and ParametersParameterDecorator#patchset_data of the first parameter to patch_body_list[:JSONPatch][TYPE]. Two kinds of entry raise here. Neither error is rescued, so generation stops before any test generator runs:
      - The type of the first parameter is not add, replace, test, move, copy, remove or delete. FHIRPath Patch "insert" is one such value. normalize_operation raises StandardError "Unsupported operation OP".
      - The entry resource is not a Parameters resource with at least one parameter, for example a Binary carrying a JSON Patch. update_result raises NoMethodError.
   4. The result goes to demodata.yml in BASE_OUTPUT_DIR, overwriting an existing file, next to the resource_ids the runtime also reads.

#### Step G1: Entry point

1. Generator#generate calls generate_patch_tests after generate_update_tests. Then generate_questionnaire_usage runs, then generate_groups and generate_suites.
2. Generator#generate_patch_tests calls PatchTestGenerator.generate(ig_metadata, base_output_dir, ig_resources).

#### Step G2: Loop over groups and skip

PatchTestGenerator.generate walks ig_metadata.groups (all groups, not ordered_groups). PatchTestGenerator.group_generate skips a group when PatchTestGenerator.skip_generate? is true, that is when either rule holds:

1. Config skip: Registry.get(:config_keeper).exclude_resource?(group.profile_url, group.resource) is truthy. It checks skip_generation, then skip, under configs.profiles.PROFILE_URL and configs.resources.RESOURCE_TYPE.
2. No patch interaction: PatchTestGenerator.patch_interaction(group) finds no entry in group.interactions with code "patch". The expectation (SHALL, SHOULD, MAY) does not matter.

A skipped group gets no file and no tests entry. Otherwise, for each patch_option in PATCH_TEST_TYPES (only "FHIRPathJSON"), PatchTestGenerator.new(group, base_output_dir, ig_metadata, patch_option, ig_resources).generate runs. The constructor calls BasicTestGenerator#initialize, then stores test_type, ig_resources and config = Registry.get(:config_keeper).

#### Step G3: Render patch.rb.erb

template_type is TEMPLATE_TYPES[:PATCH] ("patch"), so BasicTestGenerator#template reads templates/patch.rb.erb and BasicTestGenerator#output renders it with ERB against the generator instance. The template calls:

| Template value | Method | Result |
|----------------|--------|--------|
| outer module | BasicTestGenerator#suite_module_name | suite.title without spaces plus "TestKit" |
| inner module | BasicTestGenerator#module_name | ig_module_name_prefix plus reformatted_version.upcase |
| class | BasicTestGenerator#class_name | upper camel profile name plus test_type plus "PatchTest", for example PatientFHIRPathJSONPatchTest |
| title, description | PatchTestGenerator#conformance_expectation, PatchTestGenerator#humanized_option | :expectation of the patch interaction; "FHIRPath Patch in JSON format" |
| SNAKE_RESOURCE_TYPE_ids input | PatchTestGenerator#ids_input_data | declared only if needs_ids_input? (Step G4) |
| id | BasicTestGenerator#test_id | IG_TEST_ID_PREFIX_VERSION_PROFILE_IDENTIFIER_fhirpath_json_patch_test (test_id_option plus "patch_test") |
| resource_type | BasicTestGenerator#resource_type | group_metadata.resource |
| run block | PatchTestGenerator#executor | perform_fhirpath_patch_json_test |

humanized_option, test_id_option and executor read PatchTestGeneratorHelpers#current_test_data:

1. current_test_data builds a hash with all four types at once: xml_test_data(patchset_with_dec), json_test_data(patchset_with_dec), fhirpath_xml_data(parameters_resource) and fhirpath_json_data(parameters_resource). This happens on every call, whatever test_type is.
2. transaction_bundles calls ig_resources.get_resources_by_type("Bundle") and keeps bundles with type "transaction". It returns [] when ig_resources is nil.
3. patch_entry is the first entry of those bundles where BundleEntryDecorator#bundle_entry_patch_parameter?(resource_type) is true: request.local_method is "PATCH", the first segment of request.url equals the resource type, and the entry resource is a Parameters resource. All three are read before they are combined, so an entry without a request or without a resource raises NoMethodError here. A DELETE entry is an example of the second. The error is not rescued and stops the whole generation. Entries after the first match are not read.
4. patchset_with_dec passes the first parameter of patch_entry to ParametersParameterDecorator#patchset_data, which raises "Unsupported operation OP" as in Step G0. Through Generator#generate this raise is not reached: patch_entry is a PATCH entry of an IG Bundle, so extract_demodata already raised on the same first parameter in Step G0. It applies only when PatchTestGenerator runs without extract_demodata.
5. parameters_resource is patch_entry.resource.to_hash, or nil.
6. If test_type is not a key of the hash, it raises "Unknown patch option: TEST_TYPE".

PatchTestGenerator#patchset and PatchTestGenerator#create_patch_data exist, but the template does not call them.

The rendered class also defines self.demodata, which loads demodata.yml from the parent folder, self.metadata, which loads metadata.yml from its own folder, and resource_type.

#### Step G4: The SNAKE_RESOURCE_TYPE_ids input (optional)

PatchTestGenerator#ids_input_data returns nil unless group_metadata.needs_ids_input? is true. Otherwise the template declares:

- id: SNAKE_RESOURCE_TYPE_ids, for example medication_request_ids;
- title: "RESOURCE_TYPE IDs", for example "MedicationRequest IDs";
- description: "Comma separated list of " plus the snake-case type with spaces, for example "Comma separated list of medication request";
- default: constants["patch_ids.SNAKE_RESOURCE_TYPE"], or "";
- optional: false.

Read and search tests can declare an input with the same id, with a default from read_ids.SNAKE_RESOURCE_TYPE (GeneratorConfigKeeper#read_test_ids_inputs). perform_fhirpath_patch_json_test reads neither.

#### Step G5: Write the file and register the test

BasicTestGenerator#generate:

1. FileUtils.mkdir_p(BASE_OUTPUT_DIR/PROFILE_IDENTIFIER).
2. File.write of class_name.underscore plus ".rb", for example patient_fhir_path_json_patch_test.rb. This overwrites an existing file, including edits made by hand.
3. group_metadata.add_test(id: test_id, file_name:, kind: "patch", **test_details). PatchTestGenerator does not override test_details, so it adds nothing. add_test appends { id:, file_name: } to tests (to the front only if the group is delayed? and the id contains "read") and records the kind, which GroupMetadata#find_test("patch") uses later.

PatchTestGenerator.generate returns the groups array; Generator#generate ignores it. The results are the files on disk and the updated GroupMetadata#tests lists.

#### Step G6: Later steps that use the test

1. generate_questionnaire_usage runs only when configs.generic.questionnaire_usage_tracing is true. For an IG Questionnaire whose extraction template patches a resource (a TemplateExtractExtensionPatchRequestUrl part), QuestionnaireUsage finds the group's PATCH test through find_test("patch") and writes a description for it.
2. generate_groups (GroupGenerator) adds a require_relative for each file_name and a `test from: :TEST_ID` line for each id to the group file. When step 1 wrote a description for the test, that line carries a `do description ... end` block that appends it to the test's own description. The group's metadata.yml, with the tests list, is written too.
3. generate_suites declares the optional extra_bundle suite input ("Extra Transaction Bundle", a textarea) when IGMetadata#patch_interaction_exists? is true, that is when any group has a patch interaction.

### Runtime

Everything below runs inside the generated test's run block. `response`, `scratch`, `skip`, `info`, `assert` and the request helpers come from Inferno. demodata and metadata are delegated to the class methods through Forwardable in BasicTest.

#### Step R0: Entry point

The run block calls PatchTest#perform_fhirpath_patch_json_test. Steps R1 to R6 follow it line by line:

```ruby
def perform_fhirpath_patch_json_test
  patchsets = patch_body_list_by_patch_type_and_resource_type("FHIRPATHPatchJson", resource_type)
  skip skip_message(resource_type) if patchsets.nil? || patchsets.empty?

  available_resource_id_list.uniq.product(patchsets[0..9]).each do |resource_id, parameters_resource_hash|
    fhir_fhirpath_patch_json(resource_type, resource_id, parameters_resource_hash)
    break if [SUCCESS, SUCCESS_NO_CONTENT].include?(response[:status])
  end

  assert_patch_status
end
```

#### Step R1: Load the patch bodies

1. patch_body_list_by_patch_type_and_resource_type("FHIRPATHPatchJson", resource_type) calls patch_body_list_by_patch_type, which calls BasicTest#patch_body_list.
2. patch_body_list picks the source:
   1. If extra_bundle is nil, it uses demodata.patch_body_list.
   2. Otherwise it calls patch_body_list_from_input (Step R1a).
   3. The value is memoized in scratch[:patch_body_list] with ||=. The source expression is evaluated before the ||= check, so patch_body_list_from_input runs on every call while extra_bundle is set.
3. patch_body_list_by_patch_type returns patch_body_list[:FHIRPATHPatchJson], or {} if that key is missing.
4. [resource_type].reverse is called on it, so the last PATCH entry for the type comes first. If the resource type has no key, nil.reverse raises NoMethodError, which is not rescued: with demodata.yml only, a group whose type has no PATCH entry in the IG ends in error, not skip. The trailing || [] never applies.

#### Step R1a: Read patch bodies from extra_bundle (optional)

This step runs only when the extra_bundle input is not nil. Inferno stores a blank input as nil. Item 2 turns a parse error into a skip. The other errors below are not rescued and end the test in error.

1. info "The test suite will use the data from the provided bundle to PATCH resources".
2. parse_fhir_resource(extra_bundle) calls FHIR.from_contents. Any StandardError, for example invalid JSON, becomes skip "Can't create resource from provided data: MESSAGE". JSON that is valid but not a Bundle passes this step, and bundle.entry then raises NoMethodError.
3. bundle.entry.select keeps entries whose request.local_method is "PATCH". The block uses return false for an entry with a nil request, which returns false from patch_body_list_from_input itself. patch_body_list then becomes false, and false[:FHIRPATHPatchJson] raises NoMethodError.
4. get_patch_body_list starts from BasicTestHelpers#default_patch_body_list, which holds empty arrays for the test's resource_type only, under both :FHIRPATHPatchJson and :JSONPatch.
5. For each PATCH entry, the resource type is the first segment of request.url; entry.resource.source_hash is appended under :FHIRPATHPatchJson and ParametersParameterDecorator#patchset_data of the first parameter under :JSONPatch. patchset_data raises StandardError "Unsupported operation OP" as in Step G0. An entry for a different resource type hits a nil array and raises NoMethodError.

#### Step R2: Skip if there is nothing to send, take at most ten bodies

1. If patchsets is nil or empty: skip "No RESOURCE_TYPE data provided for patch test" (PatchTest#skip_message). An empty array is possible through extra_bundle, because default_patch_body_list creates an empty array for the resource type.
2. Only patchsets[0..9], the first ten bodies, are used.

#### Step R3: Collect resource ids (BasicTest#available_resource_id_list)

1. The ids of teardown_candidates (scratch[:teardown_candidates]) whose resourceType equals resource_type, if there are any. These are resources that earlier tests in the session registered with register_teardown_candidate, for example a CREATE test. They are not capped.
2. Otherwise the first ten entries of existing_demo_resources, which is demo_resources[resource_type]. demo_resources is scratch[:resource_ids] ||= demodata.resource_ids.
3. If that list is empty: skip "Can't find ID of resource RESOURCE_TYPE for UPDATE".

The SNAKE_RESOURCE_TYPE_ids input (Step G4) is not read.

#### Step R4: Pair ids with bodies

1. .uniq removes duplicate ids.
2. .product(patchsets[0..9]) builds every [resource_id, parameters_resource_hash] pair.
3. The order is id by id: all bodies for the first id come before any body for the second id.

#### Step R5: Send PATCH requests until one succeeds (PatchTest#fhir_fhirpath_patch_json)

**With fhir_client 6.2.0 this step raises NoMethodError at item 6, on the first pair.** Item 7 and Step R6 describe the code as written; no generated test reaches them.

For each pair:

1. store_request_and_refresh_token(fhir_client(:default), nil, []) refreshes the access token if needed and stores the returned FHIR::ClientReply as an outgoing request.
2. tcp_exception_handler turns a Faraday::ConnectionFailed or SocketError whose message contains "Failed to open TCP" into an assertion failure. fhir_client raises a SocketError when the host name cannot be resolved, so that case fails. Any other error, a refused connection (Errno::ECONNREFUSED) included, is not turned into a failure and ends the test in error.
3. headers = fhir_client.fhir_headers, then Content-Type and Accept are set to application/fhir+json. fhir_headers builds a new hash each time, and this one is not passed on.
4. body = parameters_resource_hash.to_json, a String.
5. fhir_client.partial_update(fhir_class_from_resource_type(resource_type), resource_id, body).
6. Inside fhir_client 6.2.0, the Inferno client uses default_json, so partial_update sets Content-Type to application/json-patch+json. FHIR::Client#patch then calls request_patch_payload(body, that type), which calls body.each. A String has no each method, so NoMethodError is raised before any HTTP request is sent. It is not rescued, no request is stored, and Inferno reports the test as an error. inferno_core 1.6.0 sets this up: its FHIR client builder calls default_json.
7. If response[:status] is 200 or 204, the loop stops with break. Otherwise the next pair is tried. Nothing is carried over between requests.

#### Step R6: Assert

1. assert_patch_status reads response[:status] of the last stored request and asserts that it is 200 or 204. Because the loop stops on the first success, the last request is successful only if some request succeeded.
2. On failure the message is "Response status is STATUS. Expected 200 or 204", with the status of the last request.
3. The response body and meta.versionId are not checked.

## Skips, failures and errors

### While generating

None of these errors are rescued. The generator stops and leaves the files it has already written.

| Message | Cause | Fix |
|---------|-------|-----|
| Unsupported operation OP (StandardError) | The first parameter of a PATCH entry in an IG Bundle has an operation type that JSON Patch conversion does not support, for example insert (Step G0). | Change that operation in the IG example, or remove the entry. |
| ``undefined method `parameter' for FHIR::R4::Binary`` | A PATCH entry holds a resource other than Parameters (Step G0). | Replace it with a Parameters resource, or remove the entry. |
| ``undefined method `local_method' for nil`` | An entry in a transaction Bundle has no request (Step G3). | Add the request, or change the Bundle type if it is not a transaction. |
| ``undefined method `resourceType' for nil`` | An entry in a transaction Bundle has no resource, for example a DELETE, and comes before the first matching PATCH entry (Step G3). | Remove the entry from the IG example. |

### While running

Inferno shows an error as "Error: MESSAGE" with the line that raised it.

| Result | Message | Cause | Fix |
|--------|---------|-------|-----|
| error | ``undefined method `each' for an instance of String`` | fhir_client 6.2.0 reads the Parameters body as a JSON Patch array (Step R5). | None through config or inputs. fhir_fhirpath_patch_json has to change. |
| error | ``undefined method `reverse' for nil`` | extra_bundle is blank and no IG Bundle has a PATCH entry for the type (Step R1). | Add a PATCH entry for the type to an IG example Bundle and generate again, or fill in [extra_bundle](#extra_bundle). |
| error | ``undefined method `<<' for nil`` | extra_bundle has a PATCH entry for another resource type (Step R1a). | Keep entries for one type only, and run only that type's PATCH test. |
| error | ``undefined method `[]' for false`` | An entry in extra_bundle has no request (Step R1a). | Add the request or remove the entry. |
| error | ``undefined method `entry' for ...`` | extra_bundle is valid JSON but not a Bundle (Step R1a). | Enter a Bundle. |
| error | Unsupported operation OP | The first parameter of a PATCH entry in extra_bundle has an unsupported operation type (Step R1a). | Use add, replace, test, move, copy, remove or delete. |
| skip | No RESOURCE_TYPE data provided for patch test | extra_bundle has no PATCH entries (Step R2). | Add a PATCH entry, or leave the input blank to use demodata.yml. |
| skip | Can't create resource from provided data: MESSAGE | extra_bundle is not valid JSON (Step R1a). | Correct the JSON. |
| skip | Can't find ID of resource RESOURCE_TYPE for UPDATE | No earlier test registered a resource of the type, and demodata.yml has no ids for it (Step R3). The message says UPDATE because both tests share the method. | Run the type's CREATE test first, or add an example of the type to the IG and generate again. |
| fail | Response status is STATUS. Expected 200 or 204 | No id and body pair succeeded. STATUS belongs to the last request (Step R6). | Read each request in the request log. |
| fail | A message that contains "Failed to open TCP" | The host name of the server cannot be resolved (Step R5). A refused connection ends the test in error instead. | Check the server URL. |

The test passes when some request returns 200 or 204.

## Not generated / not implemented

Paths are relative to lib/inferno_suite_generator/.

- Only one patch type is generated. `generators/patch_test_generator.rb:21` sets PATCH_TEST_TYPES = %w[FHIRPathJSON]; the full list is the comment on line 20. PatchTestGeneratorHelpers still maps XML, JSON and FHIRPathXML to executors (`utils/patch_test_generator_helpers.rb:10-35`), but no generator asks for them.
- perform_json_patch_test has runtime code but is never generated (`test_modules/patch_test.rb:28-40`). It reads the :JSONPatch bodies that add_patch_body_list also writes, uses only the first id that does not answer 404, and sends the patch with inferno_core's fhir_patch.
- perform_xml_patch_test (`test_modules/patch_test.rb:42-45`) and perform_fhirpath_patch_xml_text (`test_modules/patch_test.rb:59-62`) only call skip "Not implemented".
- Code in PatchTest that no path calls: resource_ids_fn, resource_ids_exists? and fetch_resource_ids (`test_modules/patch_test.rb:66-76`), resource_payload_for_input, which calls a patch_data method that no longer exists (`test_modules/patch_test.rb:78-82`), and error_message_version (`test_modules/patch_test.rb:99-101`).

The four variants side by side. Executors are in `test_modules/patch_test.rb`, helpers in `utils/patch_test_generator_helpers.rb`, and the Content-Type is the CONTENT_TYPE_HEADERS entry (`test_modules/patch_test.rb:21-26`).

| Variant | PATCH_TEST_TYPES value | Generated | Executor | Helper | Content-Type | Executor body |
|---------|------------------------|-----------|----------|--------|--------------|---------------|
| JSON Patch | JSON | no | perform_json_patch_test (:28-40) | json_test_data (:19-26) | "JSONPatch" => application/json-patch+json (:22) | implementation |
| XML Patch | XML | no | perform_xml_patch_test (:42-45) | xml_test_data (:10-17) | "XMLPatch" => application/xml-patch+xml (:23) | stub that skips |
| FHIRPath XML | FHIRPathXML | no | perform_fhirpath_patch_xml_text (:59-62) | fhirpath_xml_data (:28-35) | "FHIRPathPatchXML" => application/fhir+xml (:25) | stub that skips |
| FHIRPath JSON | FHIRPathJSON | yes | perform_fhirpath_patch_json_test (:47-57) | fhirpath_json_data (:37-44) | "FHIRPathPatchJSON" => application/fhir+json (:24) | implementation |

Only the FHIRPathPatchJSON entry is read, by fhir_fhirpath_patch_json (`test_modules/patch_test.rb:107-108`), and the headers it builds are not sent (Step R5). perform_json_patch_test sends through inferno_core's fhir_patch and the two stubs send nothing, so no code reads the other three entries.

PATCH_TEST_TYPES is the only switch. No config key, constant or test input selects a variant, so generating another one means changing PATCH_TEST_TYPES in `generators/patch_test_generator.rb:21`.

The generator code below is not used by templates/patch.rb.erb. The template renders only humanized_option, test_id_option and executor from current_test_data, and those three are fixed per variant.

- PatchTestGenerator#create_patch_data (`generators/patch_test_generator.rb:69-73`) calls PatchTestGenerator#patchset (`generators/patch_test_generator.rb:85-87`) at `generators/patch_test_generator.rb:72`, but nothing calls create_patch_data, so no live path uses either. patchset returns the "patchset" value of current_test_data: the JSON Patch operation for JSON and XML, the Parameters hash for the two FHIRPath variants.
- BundleEntryDecorator#bundle_entry_patch_parameter? (`decorators/bundle_entry_decorator.rb:20-28`) is called only by patch_entry (`utils/patch_test_generator_helpers.rb:54-58`). patch_entry feeds patchset_with_dec (`utils/patch_test_generator_helpers.rb:46-48`) for the JSON and XML entries and parameters_resource (`utils/patch_test_generator_helpers.rb:60-62`) for the FHIRPath entries. Both end up only under "patchset". current_test_data (`utils/patch_test_generator_helpers.rb:69-79`) builds all four entries on every call, so the PATCH-entry lookup and the JSON Patch conversion run on every render, also for FHIRPathJSON.

The following code and data serve only JSON Patch:

- The :JSONPatch half of patch_body_list. add_patch_body_list (`extractors/ig_demodata_extractor.rb:72-82`) writes it to every demodata.yml next to :FHIRPATHPatchJson, through initiate_empty_result, initiate_empty_arrays_for_resource_types and update_result (`extractors/ig_demodata_extractor.rb:107-124`). When extra_bundle is set, get_patch_body_list rebuilds it at runtime (`test_modules/basic_test.rb:155-167`), starting from default_patch_body_list (`utils/basic_test_helpers.rb:13-22`). Only perform_json_patch_test reads it (`test_modules/patch_test.rb:29`), so no generated test reads it.
- ParametersParameterDecorator (`decorators/parameters_parameter_decorator.rb`). patchset_data turns one FHIRPath Patch parameter into one JSON Patch operation (op, path, value). Its callers all build JSON Patch data: update_result, get_patch_body_list, patchset_with_dec and ParametersDecorator#to_json_patch.
- ParametersDecorator#to_json_patch (`decorators/parameters_decorator.rb:14-24`), which would convert every parameter of a Parameters resource.

Known limits:

- Only the first parameter of each Parameters resource is converted. update_result, get_patch_body_list and patchset_with_dec all pass parameter.first to ParametersParameterDecorator, so the other operations of a multi-operation FHIRPath Patch get no JSON Patch counterpart.
- normalize_operation (`decorators/parameters_parameter_decorator.rb:23-33`) raises StandardError "Unsupported operation OP" for any operation type other than add, replace, test, move, copy, remove or delete, for example FHIRPath Patch "insert". Although JSON Patch is not generated, the conversion runs anyway, so this stops generation in Step G0 and ends the FHIRPath JSON test in error in Step R1a.
- The PATCH-entry lookup runs on every render although its result is not rendered, and it can raise. An entry without a request or without a resource in an IG transaction Bundle raises NoMethodError in bundle_entry_patch_parameter? and stops generation (Step G3).
- perform_json_patch_test has not been generated since commit 2a59d20 (before a545637 it was generated alongside perform_fhirpath_patch_json_test, and between commits a545637 and 2a59d20 it was the only generated executor), and no test in test/ runs it. The method and the BasicTest code it calls changed after 2a59d20, for example commit 61c3278 replaced assert_patch_success with assert_patch_status, so its current code is untested.
- The executor name perform_fhirpath_patch_xml_text is misspelled: "text" stands for "test".
- ParametersDecorator#to_json_patch has no caller. It adds the Hash from patchset_data to an Array with +=, so it would raise TypeError if called.

## 4. Diagrams

### Generation flow

Step G3 is drawn in [Render patch.rb.erb](#render-patchrberb).

```mermaid
flowchart TD
    start([Start]) --> loop_a@{ shape: notch-pent, label: "G2: Loop A, for each<br/>group in the IG" }
    loop_a --> skip{"G2: Config skips<br/>the group?"}
    skip -- no --> patch{"G2: Group declares<br/>the patch interaction?"}
    patch -- yes --> render[["G3: Render patch.rb.erb<br/>for FHIRPath JSON, the only type"]]
    render --> file@{ shape: doc, label: "G5: Test file, written<br/>over any old one" }
    render -- raises --> stops([Generation stops])
    file --> register["G5: Register the test<br/>on the group"]
    register --> end_a@{ shape: notch-pent, label: "End of loop A" }
    skip -- yes --> end_a
    patch -- no --> end_a
    end_a --> finish([End])
```

The schemes in this document use the symbols of ISO 5807:1985. A parallelogram is data, a rectangle with a wavy bottom is a file that gets written, a rectangle is a process, a rectangle with double sides is a process described elsewhere, a rhombus is a decision, and a rectangle with cut top corners starts or ends a loop.

### Render patch.rb.erb

Steps G3 and G4 in full.

```mermaid
flowchart TD
    start([Start]) --> bundles["G3: Take the transaction<br/>Bundles of the IG"]
    bundles --> loop_a@{ shape: notch-pent, label: "G3: Loop A, for each<br/>entry of those Bundles" }
    loop_a --> complete{"G3: Entry has a request<br/>and a resource?"}
    complete -- no --> stops([Generation stops])
    complete -- yes --> match{"G3: PATCH entry for the type<br/>with a Parameters resource?"}
    match -- no --> end_a@{ shape: notch-pent, label: "End of loop A" }
    match -- yes --> convert["G3: Convert its first parameter<br/>to a JSON Patch operation"]
    convert --> supported{"G3: Operation type<br/>supported?"}
    supported -- no --> stops
    supported -- yes --> keep["G3: Keep its Parameters<br/>resource as a hash"]
    end_a --> none["G3: No Parameters and<br/>no JSON Patch operation"]
    keep --> build["G3: Build the data of all four types:<br/>XML, JSON, FHIRPath XML, FHIRPath JSON"]
    none --> build
    build --> known{"G3: Test type is<br/>one of the four?"}
    known -- no --> stops
    known -- yes --> take["G3: Take the title text, id part<br/>and executor of the test type"]
    take --> needs{"G4: Group has no SHALL<br/>create interaction?"}
    needs -- yes --> input["G4: Declare the TYPE_ids input,<br/>default from the constants"]
    needs -- no --> finish([End])
    input --> finish
```

### Runtime flow

```mermaid
flowchart TD
    start([Start]) --> given{"R1: extra_bundle<br/>input given?"}
    given -- no --> demo["R1: Take the body list<br/>from demodata.yml"]
    given -- yes --> parsed{"R1a: Input is valid<br/>JSON or XML?"}
    parsed -- no --> skip_parse(["Skip: Can't create resource<br/>from provided data: MESSAGE"])
    parsed -- yes --> bundle{"R1a: Input is<br/>a Bundle?"}
    bundle -- no --> error([Error])
    bundle -- yes --> requests{"R1a: Every entry<br/>has a request?"}
    requests -- no --> error
    requests -- yes --> loop_a@{ shape: notch-pent, label: "R1a: Loop A, for each<br/>PATCH entry" }
    loop_a --> same{"R1a: Entry is for<br/>the test's type?"}
    same -- no --> error
    same -- yes --> op{"R1a: First operation<br/>type supported?"}
    op -- no --> error
    op -- yes --> add["R1a: Add the body<br/>to the list"]
    add --> end_a@{ shape: notch-pent, label: "End of loop A" }
    end_a --> scratch["R1: Use the body list already in scratch,<br/>else keep this one there"]
    demo --> scratch
    scratch --> has{"R1: The type is<br/>in the list?"}
    has -- no --> error
    has -- yes --> take["R1: Take the type's bodies,<br/>last one first"]
    take --> any{"R2: Any body?"}
    any -- no --> skip_body(["Skip: No TYPE data<br/>provided for patch test"])
    any -- yes --> ten["R2: Keep the first ten bodies"]
    ten --> teardown{"R3: Earlier tests left<br/>resources of the type?"}
    teardown -- yes --> all_ids["R3: Take all their ids"]
    teardown -- no --> demo_ids["R3: Take the first ten<br/>resource ids of the type"]
    demo_ids --> any_id{"R3: Any id?"}
    any_id -- no --> skip_id(["Skip: Can't find ID of<br/>resource TYPE for UPDATE"])
    any_id -- yes --> pair["R4: Pair each distinct id<br/>with each body, id by id"]
    all_ids --> pair
    pair --> loop_b@{ shape: notch-pent, label: "R5: Loop B, for each pair" }
    loop_b --> request["R5: PATCH [base]/TYPE/id"]
    request --> ok{"R5: Status is<br/>200 or 204?"}
    ok -- no --> end_b@{ shape: notch-pent, label: "End of loop B" }
    ok -- yes --> last{"R6: Last status is<br/>200 or 204?"}
    end_b --> last
    last -- yes --> pass([Pass])
    last -- no --> fail_status(["Fail: Response status is STATUS.<br/>Expected 200 or 204"])
    request -- with fhir_client 6.2.0,<br/>before the request is sent --> error
    request -- host name not found --> fail_tcp(["Fail: Failed to open TCP connection<br/>to HOST:PORT (REASON)"])
    request -- connection refused<br/>or other error --> error
```

### Data the test reads

```mermaid
flowchart TD
    start([Start]) --> load["R1: Load the patch bodies"]
    demo_bodies[/"patch_body_list<br/>demodata.yml"/] --> load
    bundle_input[/"extra_bundle<br/>test input"/] --> load
    load --> body_list[/"patch_body_list<br/>scratch, first list of the run"/]
    load --> ten["R2: Keep at most ten bodies"]
    body_list --> ten
    ten --> ids["R3: Collect resource ids"]
    teardown[/"teardown_candidates<br/>scratch, from earlier tests"/] --> ids
    resource_ids[/"resource_ids<br/>scratch, from demodata.yml"/] --> ids
    ids --> pair["R4: Pair ids with bodies"]
    pair --> send["R5: Send PATCH requests"]
    send --> check["R6: Check the last status"]
    check --> finish([End])
```
