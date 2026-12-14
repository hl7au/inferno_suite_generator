# CREATE tests

## The idea

Where the IG's CapabilityStatement lists `create` for a resource, the kit gets one test that asks two questions:

1. Does the server accept a new resource?
2. Does it return that resource with an id?

## How it works

Take Patient as an example:

1. The test picks a Patient example that came with the IG.
2. If the example refers to other resources, the test replaces those references with ids that exist on the server.
3. It applies any value changes set by the kit author, then sends the Patient to the server.
4. If the server answers "created" (201) and returns a Patient with an id, the test passes.
5. The kit remembers the new Patient, so the update and patch tests that follow can use it.

## What testers see

| What the server does | Result |
|---|---|
| Answers 201 and returns the resource with an id | **Pass** |
| Answers with any other status, including 200 | **Fail** |
| Answers 201, but returns a different resource type (for example, an OperationOutcome) | **Fail** |
| Answers 201, but the returned resource has no id | **Fail** |
| Nothing was sent, because the kit has no suitable example | **Skip** |
| Can't be reached | **Fail** or **Error**, depending on the cause |

## When the test appears

It's generated only if both of these are true:

- The IG's CapabilityStatement lists `create` for that resource.
- The kit hasn't excluded the resource or profile.

## What can be configured

- **Kit authors** can choose which examples may be sent (`resources_to_create_filter`) and change values just before sending (`create_resource_overrides`). Both are optional and need the kit to be generated again.
- **Testers** can list ids of existing resources for the test to refer to. This is also optional, and only appears for resources that have references.

## Details

1. **Expectation:** SHALL, SHOULD or MAY appears in the test title, but the test is never marked optional. A server that fails a MAY create still gets a failure.
2. **Multi profile behavior:** When several profiles share a resource type, the test prefers an example made for its own profile. If there is none, it logs a warning and uses any example of that type.
3. **Cleanup:** The test leaves the new resource on the server and adds it to a cleanup list. Deleting it is up to the kit.

## Known limits

1. **No read-back.** The test trusts the server's answer and doesn't read the resource again to check it was saved.
2. **One example only.** It sends the first suitable example, not all of them.
3. **Some references aren't replaced.** Where an element can be a reference or something else, such as `medication[x]`, the example's original id is sent, and the server may reject it.
4. **Reference ids are remembered.** They are kept until Inferno restarts, so a tester who changes the list of ids may see no effect.
