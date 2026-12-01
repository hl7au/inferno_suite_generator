## InfernoSuiteGenerator

**InfernoSuiteGenerator** is a Ruby gem and Docker image for automatically generating Inferno test suites from FHIR Implementation Guides (IGs).

It analyzes an IG package, extracts profiles, search parameters and example data, and emits Ruby test classes/groups/suites ready to be plugged into an Inferno test kit.

It generates, among others:
- **Read tests** (retrieve by ID)
- **Search tests** (including multi-OR/AND, chained, identifier searches)
- **Validation tests** (profile validation)
- **Must Support tests** (required elements present)
- **Reference resolution tests**
- **Provenance `_revinclude` search tests**
- **`_include` search tests**
- **Create / Update / Patch tests** (where IG example data allows)

The primary audience is **IG authors and test-kit maintainers** who want to quickly stand up a high‑coverage Inferno suite for their IG, with contributors supported via a dedicated development section.

---

## Quickstart (IG authors)

### Requirements

- Ruby **3.3** (3.3.6 or later; if using the gem directly)
- A FHIR IG package (e.g. `*.tgz` or unpacked package directory)
- A JSON configuration file describing how your IG maps to an Inferno suite
  (see `config.example.json` / `config.example2.json` in the repo)

You can run the generator either:
- **As a Ruby gem** inside a test kit project, or
- **Via Docker** using the published container image.

### Install as a gem

In your test kit’s `Gemfile`:

```ruby
gem "inferno_suite_generator"
```

Then:

```bash
bundle install
```

### Minimal Ruby usage example

```ruby
require "inferno_suite_generator"

# Single config
InfernoSuiteGenerator::Generator.generate(["config/your_suite_config.json"])

# Base + overrides, merged in order
InfernoSuiteGenerator::Generator.generate([
                                            "config/your_suite_config.base.json",
                                            "config/your_suite_config.version_specific.json"
                                          ])
```

After running, you will have:
- Extracted metadata (`metadata.yml`)
- Extracted demo/example data (`demodata.yml`)
- Generated tests, groups and suites wired into your test kit
---

## How generation works (high‑level)

Given one or more configuration files, the generator:

1. **Loads the IG package**
   Resolves profiles, search parameters, examples and other artifacts.
2. **Extracts metadata**
   Writes a consolidated `metadata.yml` describing resources, profiles and search parameters.
3. **Extracts demo/example data**
   Writes `demodata.yml` representing IG examples, used by create/update/patch tests.
4. **Generates tests**
   Creates Ruby test classes for:
    - Search / read / include / revinclude
    - Validation and must support
    - Reference resolution
    - Create / update / patch (when example data is available)
5. **Builds groups and suites**
   Groups tests by resource, composes them into suites, and wires them into your Inferno app.
6. **Integrates with your test kit**
   Uses templates and shared modules to emit code that fits Inferno’s conventions.

Internally, the project is organised as:
- **Main generator** (`lib/inferno_suite_generator.rb`) – orchestrates the flow above
- **Extractors** (`lib/inferno_suite_generator/extractors/`) – turn IG content into metadata and demo data
- **Test generators** (`lib/inferno_suite_generator/generators/`) – emit specific test types
- **Configuration/core** (`lib/inferno_suite_generator/core/`) – configuration loading, merging and helpers
- **Templates** (`lib/inferno_suite_generator/templates/`) – ERB templates that define the emitted Ruby
- **Shared test modules** (`lib/inferno_suite_generator/test_modules/`) – common behavior for generated tests

---

## Configuration overview

The generator is driven by one or more JSON configuration files. You always pass an **array of config paths**; if there is only a single file it is still wrapped in an array.

There are two example configurations in the project root:
- `config.example.json`
- `config.example2.json`

At a high level, a config file contains:
- **`ig`** – which IG this suite targets
- **`suite`** – how the top‑level Inferno suite looks and behaves
- **`constants`** – reusable values for IDs, search defaults, comparators, etc.
- **`configs.generic`** – global behavior tweaks and custom generators
- **`configs.profiles`** – per‑profile overrides
- **`configs.resources`** – per‑resource overrides (by FHIR resource type)

### Schema and validation

[`schema/config.schema.json`](schema/config.schema.json) is a JSON Schema (draft 2020-12) for one config file. It ships in the gem, and `InfernoSuiteGenerator::CONFIG_SCHEMA_PATH` gives its path. Point a config file at it with `$schema` so editors and agents can check and complete it:

```json
{
  "$schema": "https://raw.githubusercontent.com/hl7au/inferno_suite_generator/v0.1.0/schema/config.schema.json"
}
```

Every key is optional in a single file, because override files are partial. The generator validates the **merged** config against the schema and also requires `ig.id`, `ig.version`, `suite.title` and `configs`. Unknown keys, wrong types and values outside an enum fail generation with an `ArgumentError` that lists every error with its JSON pointer. Enums are case-sensitive. `null` is rejected wherever the schema names a type; only free-form values (other constants, `create_resource_overrides`, `filter_set` and slice values) accept it. A `null` over a value an earlier file set never reaches validation, because the merge drops it.

Module names and paths are derived from `suite.title`. `suite_module_name`, `module_name_prefix` and `test_id_prefix` are not config keys, and the schema rejects them.

### How values are combined

- **Files** are deep-merged in the order given. Objects merge key by key, and a later file's value replaces an earlier one. Arrays are concatenated and de-duplicated, so a later file can add items but not remove them. `null` never overrides a value.
- **Profile and resource options**: for each profile, the generator reads an option from `configs.profiles.<profile URL>` first, then from `configs.resources.<resource type>`, then uses the default. Only a missing value, `null` or `false` falls through, so `false` on a profile does not turn off `true` on its resource type.
- **Constants**: when a profile or resource option's value is a string that names a key in `constants`, the constant's value is used instead. This is how `search_param` `default_values` and `comparators` share lists such as `"search_default_values.datetime"`.

### Key reference

Generated from the schema by `rake schema:readme`; do not edit it by hand.

<!-- config-schema:start -->
- **ig** (object): The Implementation Guide the suite tests against.
  - **id** (string): Package id of the IG. With version it forms the IG the generated suite's validator loads (id#version), unless suite.rewrite_igs is set. Required in the merged config.
    - Example: `"hl7.fhir.au.core"`
  - **version** (string): IG version. Used in the validator's IG identifier and, prefixed with v, as the version of the generated suite and groups. Required in the merged config.
    - Example: `"2.0.0-draft"`
  - **name** (string): Human-readable IG name, shown as the link text in the suite description.
    - Example: `"AU Core Implementation Guide"`
  - **link** (string): URL of the IG documentation, linked from the suite description.
    - Example: `"https://hl7.org.au/fhir/core/2.0.0-draft/index.html"`
  - **cs_profile_url** (string): Canonical URL of the CapabilityStatement that defines the server's resources and searches. Other CapabilityStatements in Bundle files are skipped. The package archive is not filtered: the first CapabilityStatement with a server rest entry is used.
    - Example: `"http://hl7.org.au/fhir/core/CapabilityStatement/au-core-responder"`
  - **cs_version_specific_url** (string): Web page of the CapabilityStatement, linked from the descriptions of generated tests and groups.
    - Example: `"https://hl7.org.au/fhir/core/2.0.0-draft/CapabilityStatement-au-core-responder.html"`
  - **package_archive_path** (string): Path to the IG package .tgz, relative to the current directory or absolute. Every JSON file in it is loaded. Skipped when the file does not exist. JSON files in lib/\<kit>/igs/ are always loaded too.
    - Example: `"lib/smart_health_checks_test_kit/igs/0.3.0.tgz"`
- **suite** (object): How the generated Inferno suite looks and behaves.
  - **title** (string): Suite title. The kit's module name (spaces removed, plus TestKit) and directory (lower case, spaces as underscores, plus _test_kit) are derived from it, and it is removed from profile titles to name groups. Required in the merged config.
    - Example: `"AU Core"`
  - **extra_json_paths** (array of string, default: `[]`): Extra FHIR Bundle files loaded together with the IG package, for example search parameters or StructureDefinitions the package lacks. These are FHIR resources, not config files. Paths are relative to the current directory or absolute; missing files are skipped.
    - Example: `["search-params.json"]`
  - **tx_server_url** (string): Terminology server the generated suite's validator uses. The TX_SERVER_URL environment variable overrides it when the suite runs.
    - Example: `"https://tx.dev.hl7.org.au/fhir"`
  - **snomed_edition** (string, default: `"au"`): SNOMED CT edition the validator resolves version-less http://snomed.info/sct codes against: an edition SCTID or an alias such as au, us, uk or intl. The SNOMED_EDITION environment variable overrides it when the suite runs. It must be an edition the terminology server carries, or the validator fails every SNOMED lookup and reports valid codes as missing from their value sets.
    - Example: `"au"`
  - **fhirpathlab_url** (string, default: `"https://fhirpath-lab.com/FhirPath"`): Base URL of the FHIRPath Lab instance that FHIRPath locations in result messages link to. Its origin is the only one allowed by the CORS rule of the suite's resource route, so it must be the URL testers actually open.
    - Example: `"https://fhirpath-lab.com/FhirPath"`
  - **fhirpathlab_serve_resources** (boolean, default: `true`): Whether the suite serves a session's fetched resources to FHIRPath Lab and links result messages to it. Set to false to generate a suite without the resource route and without FHIRPath Lab links.
  - **links** (array of object, default: `[]`): Links shown in the Inferno UI.
    - Example: `[{"label":"Report Issue","url":"https://github.com/hl7au/au-fhir-core-inferno/issues"}]`
    - **label** (string, required): Link text.
      - Example: `"Report Issue"`
    - **url** (string, required): Link target.
      - Example: `"https://github.com/hl7au/au-fhir-core-inferno/issues"`
  - **outer_groups** (array of object, default: `[]`): Hand-written groups added before or after the generated groups.
    - **import_type** (string): relative emits require_relative; any other value emits require.
      - Example: `"relative"`
    - **import_path** (string, required): Path given to require or require_relative. A relative path starts from the generated suite file.
      - Example: `"../../custom_groups/missing_data_group"`
    - **group_position** (string, required, one of: `"before"`, `"after"`): Whether the group comes before or after the generated groups.
    - **group_id** (string, required): Id of the group the suite includes.
      - Example: `"au_core_capability_statement"`
  - **extra_imports** (array of object, default: `[]`): Extra Ruby files the generated suite file requires.
    - Example: `[{"import_type":"relative","import_path":"../../custom/questionnaire_response_checks"}]`
    - **import_type** (string): relative emits require_relative; any other value emits require.
      - Example: `"relative"`
    - **import_path** (string, required): Path given to require or require_relative. A relative path starts from the generated suite file.
      - Example: `"../../custom_groups/missing_data_group"`
  - **groups_order** (array of string, default: `[]`): Profile URLs that come first in the generated groups, in this order. Profiles not listed keep their detected order after them.
    - Example: `["http://hl7.org.au/fhir/core/StructureDefinition/au-core-patient"]`
  - **validation_message_overrides** (array of object, default: `[]`): Rules that change the severity of FHIR validator messages, for example from error to warning. The first matching rule wins. Overrides run before excluded messages are filtered, so both the Messages tab and the pass or fail result use the new severity, and they also apply to nested slice issues. Generation fails when a pattern or location is not a valid regex. Escape regex characters twice in JSON.
    - Example: `[{"pattern":"The value provided \\('(xml|json|ttl)'\\) was not found in the value set 'MimeType'","from":["error"],"to":"warning","comment":"Known tx server issue"}]`
    - **pattern** (string, required): Regex matched against the full message, including the ResourceType/id: location: prefix.
      - Example: `"was not found in the value set 'MimeType'"`
    - **to** (string, required, one of: `"error"`, `"warning"`, `"info"`): Severity the message gets.
    - **from** (string or array of string, one of: `"error"`, `"warning"`, `"info"`): The rule applies only when the message has one of these severities, given as one value or a list. All severities when absent.
      - Example: `["error"]`
    - **location** (string): Regex matched against the issue location, a FHIRPath expression. Any location when absent.
      - Example: `"^Bundle\\.entry"`
    - **message_id** (string): Exact validator messageId the issue must have.
      - Example: `"Terminology_TX_NoValid_2_CC"`
    - **comment** (string): Notes for readers of the config. Not copied into the generated suite.
  - **rewrite_igs** (string): Replaces the IG the generated suite's validator loads, which is ig.id#ig.version by default. Takes a package id#version or a path to a package .tgz on the validator host.
    - Example: `"/home/igs/0.4.0-845469b.tgz"`
- **constants** (object): Named values. In profile and resource options, a string value that equals a constant name is replaced by the constant's value.
  - Example: `{"search_default_values.date":["ge1950-01-01","le2050-01-01"],"search.comparators":["gt","lt","ge","le"]}`
  - **default_fhir_server** (string): Default value of the suite's FHIR server URL input.
    - Example: `"https://fhir.hl7.org.au/aucore/fhir/DEFAULT"`
  - **keys matching `^read_ids\.[a-z][a-z0-9_]*$`** (string): Default of the IDs input of a first-class read or search test, as a comma-separated list. The key ends with the resource type in snake case, for example read_ids.practitioner_role.
    - Example: `"baratz-toni, irvine-ronny-lawrence"`
  - **keys matching `^patch_ids\.[a-z][a-z0-9_]*$`** (string): Default of the resource ID input of patch tests. The key ends with the resource type in snake case, for example patch_ids.patient.
    - Example: `"baratz-toni"`
  - **\<constant name>** (any): Any value, for example search default values or comparators referred to by name from search_param options. Key: Any name. Dots are part of the name, not nesting.
- **configs** (object): Options for the whole IG, per profile and per resource type. Required in the merged config.
  - **generic** (object): Options for the whole IG.
    - **expectation** (array of string, one of: `"SHALL"`, `"SHOULD"`, `"MAY"`, `"SHOULD-NOT"`, default: `[]`): CapabilityStatement expectations whose searches get tests. Searches with other expectations are skipped. Leaving it empty means no search tests are generated.
      - Example: `["SHALL","SHOULD","MAY"]`
    - **search_params_to_ignore** (array of string, default: `[]`): Search parameter names that get no tests, alone or in combinations.
      - Example: `["_count","_sort","_include"]`
    - **register_generators** (array of object, default: `[]`): Test generators the kit adds. Each one runs after the built-in generators of its test type.
      - **path_to_generator** (string, required): Ruby file that defines the generator, relative to the current directory.
        - Example: `"lib/au_core_test_kit/generators/custom_identifier_search/generator.rb"`
      - **generator_class** (string, required): Fully qualified class name. The generator calls its generate(ig_metadata, base_output_dir, template_path) class method.
        - Example: `"InfernoSuiteGenerator::Generator::SpecialIdentifierSearchTestGenerator"`
      - **path_to_template** (string, required): ERB template passed to the generator, relative to the current directory.
        - Example: `"lib/au_core_test_kit/generators/custom_identifier_search/template.rb.erb"`
      - **test_type** (string, required, one of: `"validation"`, `"read"`, `"search"`): Built-in generators the custom one runs after.
    - **questionnaire_usage_tracing** (boolean, default: `false`): Trace which SDC questionnaires in the IG use each profile, and add a Used in questionnaires section to the group and to the tests that make the same requests. See documentation/questionnaire_usage_tracing.md.
    - **rewrite_profile_url** (object, default: `{}`): Replaces a reference's target profile URL before reference resolution tests validate the resolved resource, for example to pin a version.
      - Example: `{"http://hl7.org.au/fhir/core/StructureDefinition/au-core-patient":"http://hl7.org.au/fhir/core/StructureDefinition/au-core-patient|1.1.0-preview"}`
      - **\<profile URL>** (string): Profile canonical to validate against instead. Key: Target profile URL as the IG states it.
  - **profiles** (object): Options per profile. A profile's value wins over the value for its resource type.
    - **\<profile URL>** (object): Options for one profile. Key: Canonical URL of the profile, without a version.
      - **skip** (boolean, default: `false`): Leave the profile out completely: no metadata, groups or tests.
      - **skip_generation** (boolean, default: `false`): Extract metadata for the profile but generate no group or tests for it.
      - **first_class_profile** (string, one of: `"read"`, `"search"`): Test the profile from IDs the tester enters; read_ids constants give the default. read gives the read test an IDs input; search gives the _id search test one. Either value makes _id the first search.
      - **forced_initial_search** (array of string, default: `[]`): Search parameter names of the search that runs first and finds the resources later tests use. When empty, the first search is patient. Ignored for a first-class profile, whose first search is _id.
        - Example: `["patient","category"]`
      - **keep_all_search_results** (boolean, default: `false`): Keep the resources of every search for later tests, not only those of the first search.
      - **override_executor** (object, default: `{}`): Replace the method that runs a search test.
        - **search** (object): Method per search, keyed by the name of its first search parameter.
          - **\<search param name>** (string, default: `"run_search_test"`): Name of a method of the search test module. Key: Name of the search's first search parameter.
            - Example: `"run_search_test_with_system"`
      - **register_extractors** (array of object, default: `[]`): Extractors that replace built-in metadata extraction for the profile.
        - **path_to_extractor** (string, required): Ruby file that defines the extractor, relative to the current directory.
          - Example: `"lib/au_core_test_kit/extractors/ms_delete/extractor.rb"`
        - **extractor_class** (string, required): Fully qualified class name.
          - Example: `"InfernoSuiteGenerator::Generator::MustSupportDeleteExtractor"`
        - **extractor_type** (string, required, one of: `"must_support"`): Metadata the extractor produces. must_support replaces the must support elements.
      - **extra_searches** (array of object, default: `[]`): _include tests added to existing searches.
        - **type** (string, required, always `"include"`): Always include.
        - **names** (array of string, required): Search parameter names of the search that gets the _include, in any order.
          - Example: `["patient"]`
        - **param** (string, required): Search parameter after the resource type in _include, as in MedicationRequest:medication.
          - Example: `"medication"`
        - **target_resource** (string, required): Resource type the _include returns.
          - Example: `"Medication"`
        - **paths** (array of string, required): Only the first item is read: the top-level element of the resource that holds the reference to the included resource.
          - Example: `["medicationReference"]`
      - **search_param** (object): Options per search parameter. comparators, multiple_or_expectation and multiple_and_expectation are only read for resource types.
        - **\<search param id>** (object): Options for one search parameter. Key: SearchParameter id for default_values, search parameter name for expectation_change.
          - **default_values** (array of string or string, default: `[]`): Values for the search definition, replacing values taken from the profile: a list, or the name of a constant that holds one. Used where a search does not take values from resources found earlier, such as fixed-value, multiple OR and status searches.
            - Example: `"search_default_values.datetime"`
          - **expectation_change** (object): Changes the expectation of the search whose first parameter has this name, but only when the IG gives it the from expectation. The merged config must set both from and to.
            - **from** (string, one of: `"SHALL"`, `"SHOULD"`, `"MAY"`, `"SHOULD-NOT"`): Expectation the IG gives.
            - **to** (string, one of: `"SHALL"`, `"SHOULD"`, `"MAY"`, `"SHOULD-NOT"`): Expectation to use instead.
      - **search_multiple_or_and_by_target_resource** (array of string, default: `[]`): Search parameter names of the search whose multiple OR and AND tests use values from the referenced resources. Must equal the search's names exactly.
        - Example: `["practitioner"]`
      - **search** (object): Extra search behaviour.
        - **test_medication_inclusion** (boolean, default: `false`): When results reference external Medication resources, repeat the search with _include=\<resource type>:medication.
      - **fixed_values_to_search** (array of string, default: `[]`): Searches that use any of these parameters take their values from the search definition (default_values or values fixed by the profile) instead of from resources found earlier.
        - Example: `["code"]`
      - **create_resource_overrides** (object, default: `{}`): Values set on the resource body before a create request is sent. ${Time.now} and ${DateTime.now} are replaced when the test runs.
        - Example: `{"dateAsserted":"${Time.now}"}`
        - **\<element path>** (any): Any JSON value. Key: Path of the element to set.
      - **resources_to_create_filter** (string): FHIRPath expression. Create and update tests only use example resources for which it returns a result.
        - Example: `"MedicationStatement.medicationCodeableConcept.exists()"`
      - **filter_set** (array of array of object, default: `[]`): The validation test only validates resources that match one of the lists. A resource matches a list when every FHIRPath expression in it returns the given value as its first result.
        - Example: `[[{"expression":"Observation.code.coding.code","value":"8867-4"}]]`
        - **expression** (string, required): FHIRPath expression.
          - Example: `"Observation.code.coding.code"`
        - **value** (any, required): Value the first result must equal.
          - Example: `"8867-4"`
      - **exclude_elements_from_must_support** (array of string, default: `[]`): Must support element paths the must support test ignores.
        - Example: `["Observation.value[x]"]`
      - **exclude_slices_from_must_support** (array of string, default: `[]`): Must support slices the must support test ignores, by slice id with or without the resource type prefix.
        - Example: `["Observation.component:systolic"]`
      - **slice_discriminator_default_value** (array of object, default: `[]`): Turns must support slices into value slices with the given values, for slices whose discriminator the generator cannot read.
        - **slice_id** (string, required): Element id of the slice.
          - Example: `"Observation.component:systolic"`
        - **value** (array of object, required): Path and value pairs a resource element must have to belong to the slice.
          - **path** (string, required): Path inside the sliced element.
            - Example: `"code.coding.code"`
          - **value** (any, required): A value or a list of values.
            - Example: `"8480-6"`
  - **resources** (object): Options for every profile of a resource type. Used when the profile does not set the option.
    - **\<resource type>** (object): Options for every profile of one resource type. Key: FHIR resource type.
      - **skip** (boolean, default: `false`): Leave the profile out completely: no metadata, groups or tests.
      - **skip_generation** (boolean, default: `false`): Extract metadata for the profile but generate no group or tests for it.
      - **first_class_profile** (string, one of: `"read"`, `"search"`): Test the profile from IDs the tester enters; read_ids constants give the default. read gives the read test an IDs input; search gives the _id search test one. Either value makes _id the first search.
      - **forced_initial_search** (array of string, default: `[]`): Search parameter names of the search that runs first and finds the resources later tests use. When empty, the first search is patient. Ignored for a first-class profile, whose first search is _id.
        - Example: `["patient","category"]`
      - **keep_all_search_results** (boolean, default: `false`): Keep the resources of every search for later tests, not only those of the first search.
      - **override_executor** (object, default: `{}`): Replace the method that runs a search test.
        - **search** (object): Method per search, keyed by the name of its first search parameter.
          - **\<search param name>** (string, default: `"run_search_test"`): Name of a method of the search test module. Key: Name of the search's first search parameter.
            - Example: `"run_search_test_with_system"`
      - **register_extractors** (array of object, default: `[]`): Extractors that replace built-in metadata extraction for the profile.
        - **path_to_extractor** (string, required): Ruby file that defines the extractor, relative to the current directory.
          - Example: `"lib/au_core_test_kit/extractors/ms_delete/extractor.rb"`
        - **extractor_class** (string, required): Fully qualified class name.
          - Example: `"InfernoSuiteGenerator::Generator::MustSupportDeleteExtractor"`
        - **extractor_type** (string, required, one of: `"must_support"`): Metadata the extractor produces. must_support replaces the must support elements.
      - **extra_searches** (array of object, default: `[]`): _include tests added to existing searches.
        - **type** (string, required, always `"include"`): Always include.
        - **names** (array of string, required): Search parameter names of the search that gets the _include, in any order.
          - Example: `["patient"]`
        - **param** (string, required): Search parameter after the resource type in _include, as in MedicationRequest:medication.
          - Example: `"medication"`
        - **target_resource** (string, required): Resource type the _include returns.
          - Example: `"Medication"`
        - **paths** (array of string, required): Only the first item is read: the top-level element of the resource that holds the reference to the included resource.
          - Example: `["medicationReference"]`
      - **search_param** (object): Options per search parameter.
        - **\<search param id>** (object): Options for one search parameter. Key: SearchParameter id, or the search parameter name for expectation_change.
          - **default_values** (array of string or string, default: `[]`): Values for the search definition, replacing values taken from the profile: a list, or the name of a constant that holds one. Used where a search does not take values from resources found earlier, such as fixed-value, multiple OR and status searches.
            - Example: `"search_default_values.datetime"`
          - **expectation_change** (object): Changes the expectation of the search whose first parameter has this name, but only when the IG gives it the from expectation. The merged config must set both from and to.
            - **from** (string, one of: `"SHALL"`, `"SHOULD"`, `"MAY"`, `"SHOULD-NOT"`): Expectation the IG gives.
            - **to** (string, one of: `"SHALL"`, `"SHOULD"`, `"MAY"`, `"SHOULD-NOT"`): Expectation to use instead.
          - **comparators** (array of string or string, default: `[]`): Comparators tested as SHALL: a list, or the name of a constant that holds one. Others keep their expectation from the IG.
            - Example: `"search.comparators"`
          - **multiple_or_expectation** (string, one of: `"SHALL"`, `"SHOULD"`, `"MAY"`, `"SHOULD-NOT"`): Expectation of the multiple OR test, instead of the one in the IG.
          - **multiple_and_expectation** (string, one of: `"SHALL"`, `"SHOULD"`, `"MAY"`, `"SHOULD-NOT"`): Expectation of the multiple AND test, instead of the one in the IG.
      - **search_multiple_or_and_by_target_resource** (array of string, default: `[]`): Search parameter names of the search whose multiple OR and AND tests use values from the referenced resources. Must equal the search's names exactly.
        - Example: `["practitioner"]`
      - **search** (object): Extra search behaviour.
        - **test_medication_inclusion** (boolean, default: `false`): When results reference external Medication resources, repeat the search with _include=\<resource type>:medication.
      - **fixed_values_to_search** (array of string, default: `[]`): Searches that use any of these parameters take their values from the search definition (default_values or values fixed by the profile) instead of from resources found earlier.
        - Example: `["code"]`
      - **create_resource_overrides** (object, default: `{}`): Values set on the resource body before a create request is sent. ${Time.now} and ${DateTime.now} are replaced when the test runs.
        - Example: `{"dateAsserted":"${Time.now}"}`
        - **\<element path>** (any): Any JSON value. Key: Path of the element to set.
      - **resources_to_create_filter** (string): FHIRPath expression. Create and update tests only use example resources for which it returns a result.
        - Example: `"MedicationStatement.medicationCodeableConcept.exists()"`
      - **filter_set** (array of array of object, default: `[]`): The validation test only validates resources that match one of the lists. A resource matches a list when every FHIRPath expression in it returns the given value as its first result.
        - Example: `[[{"expression":"Observation.code.coding.code","value":"8867-4"}]]`
        - **expression** (string, required): FHIRPath expression.
          - Example: `"Observation.code.coding.code"`
        - **value** (any, required): Value the first result must equal.
          - Example: `"8867-4"`
      - **exclude_elements_from_must_support** (array of string, default: `[]`): Must support element paths the must support test ignores.
        - Example: `["Observation.value[x]"]`
      - **exclude_slices_from_must_support** (array of string, default: `[]`): Must support slices the must support test ignores, by slice id with or without the resource type prefix.
        - Example: `["Observation.component:systolic"]`
      - **slice_discriminator_default_value** (array of object, default: `[]`): Turns must support slices into value slices with the given values, for slices whose discriminator the generator cannot read.
        - **slice_id** (string, required): Element id of the slice.
          - Example: `"Observation.component:systolic"`
        - **value** (array of object, required): Path and value pairs a resource element must have to belong to the slice.
          - **path** (string, required): Path inside the sliced element.
            - Example: `"code.coding.code"`
          - **value** (any, required): A value or a list of values.
            - Example: `"8480-6"`
<!-- config-schema:end -->

### IGs without a CapabilityStatement

When the IG has **no CapabilityStatement** (e.g. AU PS, IPS), groups are built automatically from every profile `StructureDefinition` found in the loaded IG resources (`kind = "resource"` and `derivation = "constraint"`), grouped by resource type. This is only consulted when `ig_resources.cs_resources` is empty — IGs that publish a CapabilityStatement are unaffected, and no config is needed to opt in. Because there's no CapabilityStatement to source them from, groups built this way have no interactions, operations, or searches — only must‑support elements, mandatory elements, terminology bindings, and references. If the IG has neither a CapabilityStatement nor any profile StructureDefinitions, no groups are generated and a warning is logged.

See `config.example.json` and `config.example2.json` for a fully worked example.

---

## Serving fetched resources to FHIRPath Lab

Every generated suite can serve back any FHIR resource a test session received from the server under test, so FHIRPath Lab can load it. The route is `GET /custom/<suite_id>/resources/:session_id/:resource_type/:resource_id` (see `InfernoSuiteGenerator::FetchResourceEndpoint` in [`session_resource_endpoint.rb`](lib/inferno_suite_generator/utils/session_resource_endpoint.rb)).

The suite stores nothing of its own. The route reads the response bodies inferno-core already logs in its `requests` table for that session (see `InfernoSuiteGenerator::SessionResourceFinder` in [`session_resource_finder.rb`](lib/inferno_suite_generator/utils/session_resource_finder.rb)):

- A resource is found whether the server returned it directly (a read or a resolved reference) or as an entry of a search Bundle. Contained resources are not served.
- When a session received the same resource more than once, the most recent copy is served.
- A resource returned directly is served byte for byte as the server sent it. A Bundle entry is re-serialised, so number formatting such as trailing zeros in a decimal may differ.
- A resource becomes available once the test that fetched it has finished, because that is when inferno-core saves the test's requests.
- Retention follows the host's handling of sessions: once a session and its requests are deleted, the route answers 404. There is no separate expiry setting.

Anyone who knows the session id can read these resources, which is the same access inferno-core gives to the session's request log.

To turn this off, set `suite.fhirpathlab_serve_resources` to `false` in the config file and regenerate the suite. The generated suite then defines no `FHIRPATHLAB_URL` constant and registers no `/resources` route, so result messages are not linked to FHIRPath Lab at all.

FHIRPath Lab fetches the resource from the browser, so the `GET` route is CORS-enabled for exactly one origin: that of `fhirpathlab_url` (see `InfernoSuiteGenerator::FhirpathLabCors` in [`fhirpath_lab_cors.rb`](lib/inferno_suite_generator/utils/fhirpath_lab_cors.rb)). A request from that origin gets `Access-Control-Allow-Origin` (plus `Vary: Origin`), and the route answers the `OPTIONS` preflight allowing `GET` with the `Accept` and `Cache-Control` headers. The origin must match exactly, so `fhirpathlab_url` has to be the URL testers actually open.

Earlier revisions of the generator copied every fetched resource into two tables of their own, `kept_fhir_resources` and `kept_resource_bodies`. Nothing uses them any more; a host that ran such a revision can drop both tables.

---

## Linking FHIRPath locations to FHIRPath Lab

Validation messages that inferno-core adds to a result generally look like this:

```
Patient/123: Patient.name[0].given: Minimum required = 1, but only found 0
```

i.e. `<ResourceType>/<resource_id>: <path>: <detail>`. Every generated suite monkeypatches `Inferno::DSL::Messages#add_message` (see `InfernoSuiteGenerator::MessagesFhirpathLabPatch` in [`fhirpath_lab_message_linker.rb`](lib/inferno_suite_generator/utils/fhirpath_lab_message_linker.rb)) so that whenever a message matches this shape, `<path>` is rewritten into a link to [FHIRPath Lab](https://fhirpath-lab.com/), pre-loaded with the failing expression and the resource it was evaluated against:

```
Patient/123: [Patient.name[0].given](https://fhirpath-lab.com?expression=...&engine=fhirpath.js&resource=...): Minimum required = 1, but only found 0
```

This is a general-purpose patch: it applies to any message text passing through `add_message` (validator issues, `perform_additional_validation` results, custom test messages, etc.) — not just a specific validator code path — so long as the text matches the `<ResourceType>/<resource_id>: <path>: <detail>` pattern.

The `resource=` parameter points at this suite's [resource route](#serving-fetched-resources-to-fhirpath-lab). Linking is applied when the suite defines the `FHIRPATHLAB_URL` constant (set from `suite.fhirpathlab_url`; there is no environment variable for it) and the message belongs to a test session; otherwise messages are left untouched. A suite generated with `suite.fhirpathlab_serve_resources` set to `false` does not define `FHIRPATHLAB_URL`.

---

## Using the gem in a test kit

In a typical Inferno test kit repo you will:

1. Add `inferno_suite_generator` to the `Gemfile`.
2. Create one or more config files under `config/`.
3. Add a small Ruby script or Rake task that calls:

```ruby
InfernoSuiteGenerator::Generator.generate(["config/your_ig.json"])
   ```

4. Run that script to generate tests/groups/suites into your test kit’s structure.
5. Commit the generated code (or generate in CI as part of the build).

You can re‑run the generator whenever the IG or configuration changes; it’s designed to be part of your regular workflow.

---

## Auto-reload

Test kits built on this gem typically run a Puma web server and a Sidekiq worker in Docker for
local development, both of which need to restart whenever a generated `.rb` file under `lib/`
changes. This gem ships a shared `bin/hot-reload` watcher script so every kit doesn't have to
maintain its own copy.

It is intentionally polling-based (content hash of every `.rb` file under `lib/`, not
`inotify`/`rerun`/`listen`): Docker bind mounts from macOS and Windows/WSL2 hosts do not deliver
filesystem change events into the container, and mtimes seen inside the container are frequently
stale.

### Installing it in a test kit

Add a Rake task to the kit's `Rakefile`:

```ruby
namespace :dev_tools do
  desc "Install or update the shared bin/hot-reload watcher script"
  task :install_hot_reload do
    require "inferno_suite_generator/dev_tools/hot_reload_installer"

    installer = InfernoSuiteGenerator::DevTools::HotReloadInstaller.new
    result = installer.install!(force: ENV["FORCE"] == "1")

    case result
    when :installed
      puts "Installed bin/hot-reload (v#{installer.installed_version})."
      puts "Wire it into compose.yaml — see inferno_suite_generator's README 'Auto-reload' section."
    when :updated
      puts "Updated bin/hot-reload to v#{installer.installed_version}."
    when :up_to_date
      puts "bin/hot-reload is already up to date (v#{installer.installed_version})."
    end
  end
end
```

Then run `bundle exec rake dev_tools:install_hot_reload`. Re-running it later updates the
installed copy to whatever the gem currently ships. If the installed script has local edits
(no recognizable version marker), the task raises instead of overwriting — pass `FORCE=1` to
overwrite anyway.

### Wiring it up

Two things are the consumer kit's own responsibility, since they touch files this gem doesn't
own:

`.gitattributes` (prevents CRLF checkouts from breaking the shebang under Docker):

```
bin/hot-reload text eol=lf
*.sh text eol=lf
```

`compose.yaml`, per long-running service:

```yaml
  inferno:
    # Hot reload: restarts puma when a .rb under lib/ changes. Content-hash
    # based (see bin/hot-reload) so it works on Windows/WSL2 + macOS mounts.
    command: sh bin/hot-reload bundle exec puma
    volumes:
      - ./:/opt/inferno/   # hot-reload needs to see host-side file changes
  inferno-worker:
    command: sh bin/hot-reload bundle exec sidekiq -r ./worker.rb
    volumes:
      - ./:/opt/inferno/
```

---

## Development & CI (for contributors)

### Local development

After checking out the repo:

```bash
bin/setup
```

This installs dependencies and prepares the project. You can then use:

- `bin/console` – interactive Ruby console with the gem loaded
- `bundle exec rake schema:readme` – regenerate the README key reference after changing `schema/config.schema.json`; `rake test` runs `rake schema:check`, which fails when the two differ

### Ruby and dependencies

- This gem supports **Ruby 3.3** from 3.3.6 onward (`>= 3.3.6, < 3.4`; see `inferno_suite_generator.gemspec`). Development and CI use the version in `.ruby-version`.
- Dependencies include `deep_merge`, `inferno_core`, `json_schemer` and `jsonpath`; see the gemspec for exact versions.

### Project structure (internal)

- **Main module**: `InfernoSuiteGenerator` contains the overall orchestration
- **Generator**: coordinates extraction, metadata, test generation and suite creation
- **Test generators**: inherit from a basic generator and implement each test type
- **Extractors**: handle metadata and demo data extraction
- **Configuration**: registry‑style configuration system with helpers under `lib/inferno_suite_generator/core/`

When modifying or extending:
- **Follow existing naming and structure patterns**
- **Keep generators focused** (single responsibility)
- **Prefer overriding hook methods** over changing global algorithms
- **Update templates** when you change generated code shape

### CI

GitHub Actions CI (`.github/workflows/ci.yml`) runs on every push and executes:

- **RuboCop**: `make docker-lint`
- **Reek**: `make docker-reek`
- **Fasterer**: `make docker-fasterer`
- **Steep type checking**: `make docker-typecheck`
- **Tests**: `make docker-tests`

These use Docker for a consistent environment. For local equivalents, you can run:

- `make lint`
- `make reek`
- `make fasterer`
- `make typecheck`
- `make tests`
- or `make check` to run them all.

## Changelog

See `CHANGELOG.md` in the repository for version history.

## License

The gem is available as open source under the terms of the **Apache 2.0** license.

## Code of Conduct

Everyone interacting in this project’s codebases, issue trackers, chat rooms and mailing lists is expected to follow the project’s Code of Conduct (`CODE_OF_CONDUCT.md` in the repository).