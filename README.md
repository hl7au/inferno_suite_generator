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

The generator is driven by one or more JSON configuration files. You always pass an **array of config paths**; if there is only a single file it is still wrapped in an array, and when multiple are given they are **deep‑merged in order** (later overrides earlier).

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

### How values are combined

- **Files** are deep-merged in the order given. Objects merge key by key, and a later file's value replaces an earlier one. Arrays are concatenated and de-duplicated, so a later file can add items but not remove them. `null` never overrides a value.
- **Profile and resource options**: for each profile, the generator reads an option from `configs.profiles.<profile URL>` first, then from `configs.resources.<resource type>`, then uses the default. Only a missing value, `null` or `false` falls through, so `false` on a profile does not turn off `true` on its resource type.
- **Constants**: when a profile or resource option's value is a string that names a key in `constants`, the constant's value is used instead. This is how `search_param` `default_values` and `comparators` share lists such as `"search_default_values.datetime"`.

### IG section

- **`id`**: Implementation Guide ID
- **`version`**: IG version
- **`name`**: Human‑readable name
- **`link`**: IG documentation URL
- **`cs_profile_url`**: CapabilityStatement profile URL
- **`cs_version_specific_url`**: Version‑specific CapabilityStatement URL

### Suite section

- **`title`**: Test suite title (also used to derive Ruby module names and paths)
- **`extra_json_paths`**: Extra FHIR Bundle files loaded together with the IG package, for example search parameters or StructureDefinitions the package lacks. These are FHIR resources, not config files. Paths are relative to the current directory or absolute; missing files are skipped.
- **`tx_server_url`**: Terminology server URL used by generated tests
- **`snomed_edition`**: SNOMED CT edition the validator resolves version-less `http://snomed.info/sct` codes against, emitted as `cliContext.snomedCT`. An edition SCTID, or an alias such as `au`, `us`, `uk`, `intl`. Defaults to `au`. Must match an edition the configured `tx_server_url` actually carries: the validator otherwise fails every SNOMED lookup with "A definition for CodeSystem 'http://snomed.info/sct' version 'null' could not be found" and then reports valid codes as absent from their value sets.
- **`fhirpathlab_url`**: Base URL of a [FHIRPath Lab](https://fhirpath-lab.com/) instance used to turn FHIRPath locations in result messages into interactive debugging links (see [Linking FHIRPath locations to FHIRPath Lab](#linking-fhirpath-locations-to-fhirpath-lab)). Defaults to `https://fhirpath-lab.com/FhirPath`.
- **`fhirpathlab_serve_resources`**: Whether the suite serves a session's fetched resources to FHIRPath Lab (see [Serving fetched resources to FHIRPath Lab](#serving-fetched-resources-to-fhirpath-lab)). Defaults to `true`. Set to `false` to generate a suite without the FHIRPath Lab integration: no resource route and no FHIRPath Lab links in result messages.
- **`links`**: Links shown in the Inferno UI (e.g. “Report Issue”, “IG Documentation”)
- **`outer_groups`**: Extra groups to include before/after generated groups:
    - `import_type`
    - `import_path`
    - `group_position` (`before` / `after`)
    - `group_id`
- **`groups_order`**: Array of profile URLs controlling the order of `groups` in the generated `metadata.yml`. Profiles listed here are placed first, in the given order; any remaining profiles not listed keep their existing (auto-detected) relative order and are appended afterward.
- **`validation_message_overrides`**: Array of rules that change the severity of FHIR validator messages (for example `error` → `warning`). Each rule has:
    - `pattern` (required): regex matched against the full formatted message, including the `ResourceType/id: location:` prefix
    - `to` (required): new severity, `error`, `warning` or `info`
    - `from` (optional): array of severities; the rule only applies when the current severity is one of them
    - `location` (optional): regex matched against the issue location (FHIRPath)
    - `message_id` (optional): exact match on the validator `messageId`
    - `comment` (optional): documentation only, not emitted into the generated suite

  The first matching rule wins. Overrides run before `exclude_message` filtering, so both the Messages tab and the pass/fail result use the new severity, and they also apply to nested slice issues. Rules are validated at generation time (invalid regex or severity raises). Remember to escape regex metacharacters in JSON (`\\(`, `\\.`).

  ```json
  "validation_message_overrides": [
    {
      "pattern": "The value provided \\('(xml|json|ttl)'\\) was not found in the value set 'MimeType'",
      "from": ["error"],
      "to": "warning",
      "comment": "Known tx server issue"
    }
  ]
  ```

> **Note**: Module names and paths are derived from `suite.title`. You do **not** need to set `suite_module_name`, `module_name_prefix`, `test_id_prefix` or explicit code paths.

### Constants section

- **`default_fhir_server`**: Default FHIR server URL used in inputs
- **`read_ids.<resource>`**: Default IDs for first‑class read/search tests (e.g. `read_ids.patient`)
- **`patch_ids.<resource>`**: Default IDs for patch tests
- **`search_default_values.*`**: Named sets of default values for date/datetime/code search params
- **`search.comparators`**: Allowed comparators for date/datetime params (`gt`, `lt`, `ge`, `le`, etc.)

These constants can be referred to from profile/resource configs, allowing you to centralise and reuse values.

### Configs – generic section

- **`expectation`**: Allowed expectation levels (e.g. `["SHALL", "SHOULD", "MAY"]`)
- **`search_params_to_ignore`**: Search parameters to ignore when generating tests (e.g. `["_sort"]`)
- **`register_generators`**: Custom generators to load, each with:
    - `path_to_generator`
    - `generator_class`
    - `path_to_template`
    - `test_type`: the step the generator runs at, after the built-in generators of that step: `"validation"`, `"read"`, `"search"` or `"patch"`. See [Custom generators](#custom-generators)
- **`questionnaire_usage_tracing`**: Set to `true` to trace which SDC questionnaires in the IG use each profile, and add a "Used in questionnaires" section to the tests that make the same requests and to the group. Off by default. See [Questionnaire usage tracing](documentation/questionnaire_usage_tracing.md)

When the IG has **no CapabilityStatement** (e.g. AU PS, IPS), groups are built automatically from every profile `StructureDefinition` found in the loaded IG resources (`kind = "resource"` and `derivation = "constraint"`), grouped by resource type. This is only consulted when `ig_resources.cs_resources` is empty — IGs that publish a CapabilityStatement are unaffected, and no config is needed to opt in. Because there's no CapabilityStatement to source them from, groups built this way have no interactions, operations, or searches — only must‑support elements, mandatory elements, terminology bindings, and references. If the IG has neither a CapabilityStatement nor any profile StructureDefinitions, no groups are generated and a warning is logged.

### Custom generators

Each entry in `register_generators` names a Ruby file, a class in it and an ERB template, with paths relative to the current directory. The generator requires the file and calls the class's `generate` method at the step that `test_type` names:

| `test_type` | Runs after | Called as | If it raises |
|---|---|---|---|
| `validation`, `read`, `search` | the built-in tests of that type | `generate(ig_metadata, base_output_dir, template_path)` | the error is printed and generation goes on |
| `patch` | the patch tests, the last built-in tests | `generate(ig_metadata, base_output_dir, template_path, ig_resources)` | generation stops with the error |

`ig_resources` is the loaded IG package, an `InfernoSuiteGenerator::Generator::IGResources`.

To add a test to a group, a generator writes the test file into the group's folder and calls `group_metadata.add_test(id:, file_name:)`. A test added by a `patch` generator is listed after all of the group's built-in tests.

### Configs – profiles section

Keyed by **profile URL**; lets you tune or override behavior for specific profiles:

- **`keep_all_search_results`**: Keep all search results in Inferno scratch
- **`skip`**: Skip this profile entirely (metadata extraction and generation)
- **`skip_generation`**: Skip generation only (tests/groups/suite), while still keeping metadata extraction
- **`first_class_profile`**: Mark as first‑class `read` or `search`
- **`override_executor.search.<param>`**: Swap executors for specific search parameters
- **`forced_initial_search`**: Force initial search params (e.g. `["patient", "code"]`)
- **`register_extractors`**: Register custom extractors with:
    - `path_to_extractor`
    - `extractor_class`
    - `extractor_type` (e.g. `"must_support"`)
- **`extra_searches`**: Describe additional searches to generate, such as:
    - `{ "type": "search", "params": ["_id"] }`
    - `{ "type": "include", "param": "medication", "target_resource": "Medication", "paths": ["medicationReference"] }`
- **`search_param.<id>`**: Per‑search‑parameter options:
    - `default_values` (constant key or explicit list)
    - `multiple_and_expectation` / `multiple_or_expectation`
    - `comparators`
    - `expectation_change` (e.g. `{ "from": "SHALL", "to": "SHOULD" }`)
- **`create_resource_overrides`**: Map of FHIRPath → value applied to the resource body before a create request is sent.
  Values support `${Time.now}` and `${DateTime.now}` tokens (resolved at test runtime), e.g.:
  ```json
  "create_resource_overrides": { "dateAsserted": "${Time.now}" }
  ```
- **`must_support.remove_elements`**: Optional rules for trimming must‑support elements
- **`slice_discriminator_default_value`**: Defaults for value‑type slice discriminators; an array of objects with:
    - `slice_id`
    - optional `discriminator_path`
    - `value`: array of `{ "path": "...", "value": ... }`, where inner `value` may be scalar or an array

### Configs – resources section

Keyed by FHIR **resource type** (e.g. `"Observation"`, `"MedicationRequest"`). Options largely mirror the profile‑level settings, but apply to all profiles of that resource type:

- All options from **profiles** (other than the URL key), including `skip` and `skip_generation`
- **`search_multiple_or_and_by_target_resource`**: Configure multi‑OR/AND behavior for target‑resource params
- **`search.test_medication_inclusion`**: Enable special include tests for Medication where applicable

See `config.example.json` and `config.example2.json` for a fully worked example.

---

## Schema and validation

The config format is described by a JSON Schema in `schema/config.schema.json`, shipped with the gem; its path is `InfernoSuiteGenerator::CONFIG_SCHEMA_PATH`. Generation does not validate against it; run the validator when you want to check a config.

It takes the same ordered list of config paths as `Generator.generate`, deep-merges them, and prints one `<JSON pointer>: <message>` line per error. It exits 0 when the config is valid and 1 otherwise:

```bash
bundle exec inferno_suite_generator_validate_config config.json overrides.json
```

From Ruby, `ConfigValidator.validate` returns the same lines as an array, empty when the config is valid:

```ruby
InfernoSuiteGenerator::ConfigValidator.validate(["config.json", "overrides.json"])
```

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

### Ruby and dependencies

- This gem supports **Ruby 3.3** from 3.3.6 onward (`>= 3.3.6, < 3.4`; see `inferno_suite_generator.gemspec`). Development and CI use the version in `.ruby-version`.
- Dependencies include `deep_merge`, `inferno_core`, and `jsonpath`; see the gemspec for exact versions.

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