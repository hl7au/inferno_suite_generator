# UPDATE tests

> **Warning: the Update test can overwrite data that was already on the server.** If no earlier test created a resource of the same type, it updates up to 10 other resources it knows about and doesn't restore them. Only run it against a server whose data you can lose.

## The idea

Where the IG's CapabilityStatement lists `update` for a resource, the kit gets one or two tests:

1. **Update:** does the server save a new version of a resource that already exists?
2. **Update (Create):** does the server create a resource when the client chooses its id?

## How it works

Take Patient as an example.

**Update**

1. An earlier test creates a Patient and remembers it.
2. The test sends the first Patient example from the IG to that Patient's id. This gives it a version number to compare with.
3. It sends the next example to the same id.
4. If the server answers 200 and the version number went up, the test passes. If not, it tries the next example, then the next Patient it knows about.

**Update (Create)**

1. The test picks a Patient example that came with the IG and gives it a new random id.
2. It sends the Patient to that id, which doesn't exist on the server yet.
3. If the server answers "created" (201), the test passes.
4. The kit remembers the new Patient, so later tests can use it.

In both tests, references to other resources are first replaced with ids that exist on the server, as in the [CREATE test](create_tests.md).

## What testers see

**Update**

| What happens | Result |
|---|---|
| The server answers 200, and the version number is higher than after the previous update | **Pass** |
| The version number never goes up | **Fail** |
| The server never answers 200 (204 doesn't count) | **Fail** |
| The kit has only one example to send, so there is nothing to compare | **Fail** |
| The kit has no example, or knows no resource to update | **Skip** |
| The server can't be reached | **Fail** or **Error**, depending on the cause |

**Update (Create)**

| What happens | Result |
|---|---|
| The server answers 201 | **Pass** |
| The server answers with any other status, including 200 and 204 | **Fail** |
| The kit has no suitable example | **Skip** |
| The server can't be reached | **Fail** or **Error**, depending on the cause |

## When the tests appear

The Update test is generated only if both of these are true:

- The IG's CapabilityStatement lists `update` for that resource.
- The kit hasn't excluded the resource or profile.

The Update (Create) test also needs `updateCreate` to be true for that resource.

## What can be configured

These settings affect only the Update (Create) test. All are optional.

- **Kit authors** can choose which examples may be sent (`resources_to_create_filter`, shared with the CREATE test). The kit needs to be generated again afterwards.
- **Testers** can list ids of existing resources for the test to refer to. This only appears for resources that have references.

The value changes that kit authors can set for the CREATE test (`create_resource_overrides`) don't apply to either test.

## Details

1. **Expectation:** If the CapabilityStatement says SHALL, the test is required. Otherwise it's optional. Each test has its own expectation, and Update (Create) counts as MAY if none is given.
2. **Which resources are updated:** The Update test uses resources created earlier in the same testing session. Only if there are none of that type does it use other ids: those of the IG's examples and those found by earlier read and search tests.
3. **Multi profile behavior:** When several profiles share a resource type, the tests prefer examples made for their own profile. If there are none, they log a warning and use any example of that type.
4. **Cleanup:** Update (Create) leaves the new resource on the server and adds it to a cleanup list. Deleting it is up to the kit. The Update test adds nothing to that list, even if the server creates a resource in response.

## Known limits

1. **Two examples are needed.** With only one example to send, the Update test always fails, even if the server works correctly.
2. **Version numbers must be numbers.** A server that uses other version ids, such as random strings, can fail the Update test.
3. **The failure message is general.** The Update test doesn't say whether the status or the version was the problem. The requests in the test results show which it was.
4. **The content isn't checked.** Neither test checks that the server saved the values it was sent.
5. **Reference ids are remembered.** They are kept until Inferno restarts, so a tester's list of ids may have no effect if an earlier test already collected some.
