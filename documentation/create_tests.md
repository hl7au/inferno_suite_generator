# create_tests: how CREATE interaction tests are generated and run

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

- [lib/inferno_suite_generator/test_modules/create_test.rb](../lib/inferno_suite_generator/test_modules/create_test.rb) (CreateTest, the module every generated create test includes)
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

Two config keys shape a create test. Both are read with resolve_value, so they can be set per profile (configs.profiles.PROFILE_URL) or per resource type (configs.resources.RESOURCE_TYPE); the profile value wins.

| Config key | Getter | Default | Effect |
|------------|--------|---------|--------|
| resources_to_create_filter | GeneratorConfigKeeper#resource_to_create_filter (note: singular method, plural key) | nil | FHIRPath expression. Only demodata bodies for which it returns a non-empty result can be sent. |
| create_resource_overrides | GeneratorConfigKeeper#create_resource_overrides | {} | Map of path to value set on the body just before sending. Values may contain `${Time.now}` or `${DateTime.now}`. |

resources_to_create_filter, from [config.example2.json](../config.example2.json):

```json
"configs": {
  "resources": {
    "MedicationStatement": {
      "resources_to_create_filter": "MedicationStatement.medicationCodeableConcept.exists()"
    }
  }
}
```

create_resource_overrides, from [config.example.json](../config.example.json):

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

Skip flags (skip_generation or skip, see Step G1) also apply, as for every other test type.

## 2. Why

- Bodies stay out of the generated code. They come from demodata.yml (resource_body_list, written by extract_demodata), so the example data can change without a new generation.
- References must point at real server resources. An example body from the IG says, for example, `"subject": {"reference": "Patient/example"}`. That id rarely exists on the server under test, so the POST would fail on referential integrity. The test first collects real ids (from a search on the server, or from the references_mapping_input input) and rewrites every reference path the IG profile declares.
- Overrides cover server rules that example data breaks, such as a dateAsserted that must not be in the past. `${Time.now}` is resolved when the test runs, not when it is generated.
- The filter covers servers that support only some shapes of a resource, for example a MedicationStatement with medicationCodeableConcept but not medicationReference.
- The created resource feeds later tests. The resource goes to scratch[:teardown_candidates] and its id to scratch[:resource_ids], which UpdateTest and PatchTest read through BasicTest#available_resource_id_list. UpdateTest also reuses CreateTestHelpers and ReferenceInitializer for its own reference rewriting.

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
| resource_to_create_filter | CreateTestGenerator#resource_to_create_filter | the FHIRPath string, or nil |
| create_resource_overrides | CreateTestGenerator#create_resource_overrides | a Ruby hash literal, or {} |

The rendered class also defines self.demodata (loads demodata.yml from the parent folder), self.metadata (loads metadata.yml from its own folder), references_keeper (ReferencesKeeper.get_or_create_instance(url)) and a run block that calls perform_create_test.

Two things in this code do not do what they look like:

- create_input_data is not rendered. CreateTestGenerator#create_input_data, its private helpers read_input_data and build_input_data, and GeneratorConfigKeeper#create_test_input_data build a "GROUP_data" JSON input, but create.rb.erb never calls them. The only input a generated create test declares is references_mapping_input, and only when the group has references.
- The template assigns `@rerefences_keeper` (typo) and does not memoise with `||=`, unlike [update.rb.erb](../lib/inferno_suite_generator/templates/update.rb.erb). It works because ReferencesKeeper.get_or_create_instance always returns the same keeper for a URL.

#### Step G3: Write the file and register the test

BasicTestGenerator#generate:

1. FileUtils.mkdir_p(BASE_OUTPUT_DIR/PROFILE_IDENTIFIER).
2. File.write of class_name.underscore plus ".rb". An existing file is overwritten.
3. group_metadata.add_test(id: test_id, file_name:, kind: "create"). GroupGenerator later turns this entry into a require_relative and a `test from:` line in the group file.

### Runtime

Everything below runs inside the generated test's run block. `resource`, `url`, `scratch`, `fhir_create`, `fhir_search` and the assert helpers come from Inferno.

#### Step R0: Entry point

CreateTest#perform_create_test calls prepare_resource_for_create, then send_create_and_register with the result.

#### Step R1: Collect references (ReferenceInitializer#initiate_references_keeper)

The keeper is one ReferencesKeeper per server URL. Its references hash maps a resource type to a list of ids. Keepers live in the class-level ReferencesKeeper.entities list and nothing in the gem calls ReferencesKeeper.destroy_instance, so a keeper lasts for the whole Ruby process, across tests and across test sessions against the same URL.

1. If the keeper already holds any references, return. The first create or update test against a URL that collects at least one id fills it; while the keeper stays empty (no search results and no mapping), each test tries again. Once filled, every later test and test session against that URL reuses those ids: it skips the server search and ignores its own references_mapping_input until the Inferno process restarts.
2. add_references_from_server:
   1. fhir_get_capability_statement, then CapabilityStatementDecorator#get_resources_by_interaction("search-type") lists the types the server can search.
   2. demodata.resource_types_to_search is filtered to those types. That list is set by IGDemodataExtractor from ig_metadata.resource_types_for_references, unless demodata already had one.
   3. For each type, fhir_search(RESOURCE_TYPE), drop that request from the request log (delete_last_request), turn the response into a Bundle (FHIRSearchResponse#to_bundle).
   4. A Bundle that is missing, has no entry, or is empty is logged with info and skipped.
   5. ReferencesKeeper#add_references_from_bundle stores "TYPE/id" for every entry.
3. If references_mapping_input is present, ReferencesKeeper#add_references_from_input parses it as a JSON array of "TYPE/id" strings and appends them. Invalid JSON raises JSON::ParserError, which is not rescued, so the test ends in error. Groups without references do not declare the input, and ReferenceInitializer's default method returns nil.

ReferencesKeeper#references_for_resource_type returns the list reversed, so ids added last (the user's mapping) are used first.

#### Step R2: Pick a body (BasicTest#resource_payload_for_input)

1. BasicTest#resource_body_by_resource_type(resource_type) takes resource_body_list[RESOURCE_TYPE] from scratch, which starts as demodata.resource_body_list.
   - No bodies of the type: warning "No TYPE resources appear to be available." and an empty list.
   - Bodies whose meta.profile includes metadata.profile_url are kept. If none match, a warning is logged and all bodies of the type are used.
2. The first body that passes BasicTest#filter_resource_payload_for_input is taken. Without resources_to_create_filter every body passes; with it, evaluate_fhirpath must return a non-empty result.
3. No body left: `skip "No <Type> resource provided for create test"` (CreateTest#skip_message), for example "No Patient resource provided for create test".
4. BasicTest#parse_fhir_resource builds a FHIR model. A parse error skips with "Can't create resource from provided data: MESSAGE".

#### Step R3: Rewrite references (CreateTestHelpers#update_resource_by_references)

1. metadata.references is the group's list of `{path, profiles, resource_types}` from metadata.yml, one per Reference element of the profile.
2. Only paths present in the body are used. A choice path such as `medication[x]` is checked as `medicationReference`.
3. For each path, the first of its resource_types is taken and the keeper's first id for that type. No id: the path is left as it is.
4. SetByPath.multi_set_by_path writes `{"reference" => "TYPE/id"}` at each path, using the concrete key (for example medicationReference) for choice paths, and FHIR.from_contents rebuilds the model. The whole value at the path is replaced: other fields of the old Reference such as display or identifier are dropped, and a list-valued path (for example Observation.performer) becomes a single Reference object.

#### Step R4: Apply overrides (CreateTest#apply_create_overrides)

1. Empty create_resource_overrides: the body is returned unchanged.
2. Otherwise, for each path and value, DynamicValueResolver#resolve_dynamic_values replaces `${Time.now}` with today's date (YYYY-MM-DD) and `${DateTime.now}` with the current timestamp. Unknown tokens are left as is; the warning goes to the Inferno process's stderr through Kernel#warn, not into the test result. SetByPath.set_by_path writes the value. Paths may start with the resource type and use indexes (`name[0].family`). Choice segments are not resolved here: apply_create_overrides passes no datatype, so `medication[x]` would be written as a literal "medication[x]" key. Use the concrete element name, for example `medicationReference`. Only the reference rewrite in Step R3 resolves `[x]`.
3. FHIR.from_contents rebuilds the model.

#### Step R5: Send and check (CreateTest#send_create_and_register)

1. fhir_create(resource) posts the body. From this call on, `resource` in the helpers below is Inferno's response resource, not the body that was sent.
2. assert_response_status(201) (EXPECTED_CREATE_STATUS). Any other status fails the test.
3. assert_resource_type(resource_type). The response body must be the same resource type.
4. CreateTest#ensure_id_present asserts the response resource has an id, failing with "Expected server to return an id for created TYPE."
5. BasicTest#register_teardown_candidate appends the response resource to scratch[:teardown_candidates] unless "TYPE/id" is already there.
6. BasicTest#register_resource_id appends the id to scratch[:resource_ids][TYPE] unless it is already there.

The test passes when all of the above hold. Possible outcomes: skip (no body, or unparseable body), fail (status not 201, wrong type, no id), error (invalid JSON in references_mapping_input), pass.

## 4. Diagrams

### Generation flow

```mermaid
flowchart TD
    A["Generator#generate"] --> B["generate_create_tests"]
    B --> C["CreateTestGenerator.generate<br/>ig_metadata, base_output_dir, ig_resources"]
    C --> D{"next group in<br/>ig_metadata.groups?"}
    D -- no --> Z["return, files on disk<br/>and GroupMetadata#tests"]
    D -- yes --> E{"exclude_resource?<br/>skip_generation or skip"}
    E -- yes --> D
    E -- no --> F{"create interaction<br/>in group.interactions?"}
    F -- no --> D
    F -- yes --> G["CreateTestGenerator.new<br/>config = Registry.get"]
    G --> H["ERB render create.rb.erb"]
    H --> I{"group_metadata.references<br/>present?"}
    I -- yes --> I1["declare references_mapping_input"]
    I -- no --> J
    I1 --> J["render resource_to_create_filter<br/>and create_resource_overrides from config"]
    J --> K["FileUtils.mkdir_p + File.write<br/>PROFILE/PROFILE_create_test.rb"]
    K --> L["group_metadata.add_test<br/>kind create"]
    L --> D
    Z --> Y1["generate_groups<br/>test from and require_relative"]
    Z --> Y2["Inferno runtime<br/>perform_create_test"]
```

### Runtime sequence

```mermaid
sequenceDiagram
    participant T as Generated CreateTest
    participant K as ReferencesKeeper
    participant S as FHIR server
    participant SC as scratch

    T->>K: get_or_create_instance(url)
    alt keeper empty
        T->>S: GET metadata
        S-->>T: CapabilityStatement
        loop each searchable type in resource_types_to_search
            T->>S: GET TYPE search
            S-->>T: Bundle
            T->>K: add_references_from_bundle
        end
        opt references_mapping_input present
            T->>K: add_references_from_input
        end
    end
    T->>SC: resource_body_list for resource_type
    alt no body passes profile and filter
        T-->>T: skip No TYPE resource provided for create test
    else body found
        T->>K: references_for_resource_type per reference path
        T->>T: update_resource_by_references
        T->>T: apply_create_overrides
        T->>S: POST TYPE body
        S-->>T: status and created resource
        T->>T: assert 201, resource type, id present
        T->>SC: teardown_candidates and resource_ids
    end
```

### Data the test reads

```mermaid
flowchart LR
    subgraph DEMO["demodata.yml, suite folder"]
        D1["resource_body_list<br/>TYPE to list of bodies"]
        D2["resource_types_to_search<br/>types to search for reference ids"]
        D3["resource_ids<br/>TYPE to list of ids"]
    end
    subgraph META["metadata.yml, group folder"]
        M1["profile_url"]
        M2["references<br/>path, profiles, resource_types"]
    end
    subgraph CONF["generator config, baked in at generation"]
        C1["resources_to_create_filter"]
        C2["create_resource_overrides"]
    end
    subgraph IN["test inputs"]
        I1["references_mapping_input<br/>JSON array of TYPE/id"]
    end

    D1 --> P["resource_payload_for_input"]
    M1 --> P
    C1 --> P
    D2 --> R["initiate_references_keeper"]
    I1 --> R
    R --> U["update_resource_by_references"]
    M2 --> U
    P --> U
    U --> O["apply_create_overrides"]
    C2 --> O
    O --> F["fhir_create"]
    F --> T["register_teardown_candidate<br/>register_resource_id"]
    D3 --> T
```
