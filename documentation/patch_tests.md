# PATCH tests

> **Warning: no PATCH test can pass at the moment.** With the library version this gem currently uses (`fhir_client` 6.2.0), the test ends in an error before it sends anything to the server. No setting avoids this, and it says nothing about the server. The rest of this page describes how the test is meant to work.

## The idea

Where the IG's CapabilityStatement lists `patch` for a resource, the kit gets one test that asks one question:

- Does the server accept a small change to a resource that already exists?

The change is sent as a FHIRPath Patch in JSON: a short list of instructions such as "replace the birth date with 1930-01-01".

## How it works

Take Patient as an example:

1. An earlier test creates a Patient and remembers it.
2. The test takes the Patient patches that came with the IG, or the ones the tester entered.
3. It sends the first patch to that Patient.
4. If the server answers 200 or 204, the test passes.
5. If not, it tries the next patch, then the next Patient it knows about, until one works or there are none left.

## What testers see

| What happens | Result |
|---|---|
| The server answers 200 or 204 to any of the patches | **Pass** |
| The server answers every patch with another status | **Fail**, showing the status of the last one |
| The IG has no patch for this resource type, and the tester entered none | **Error** |
| The tester entered a Bundle with no patches in it, or text that can't be read | **Skip** |
| The kit knows no resource to patch | **Skip** |
| The server can't be reached | **Fail** or **Error**, depending on the cause |

Until the problem in the warning is fixed, every test that has a patch and a resource to send it to ends in **Error**.

## When the test appears

It's generated only if both of these are true:

- The IG's CapabilityStatement lists `patch` for that resource.
- The kit hasn't excluded the resource or profile.

## What can be configured

- **Kit authors** have no settings that change what is sent. The patches come from the example Bundles in the IG.
- **Testers** can enter their own patches in "Extra Transaction Bundle". They replace the ones from the IG. This is optional.

Some PATCH tests also ask for a list of ids, such as "MedicationRequest IDs". The field is required, but the PATCH test ignores it. The `patch_ids` setting only fills in that field, so it has no effect on the test either.

## Details

1. **Expectation:** SHALL, SHOULD or MAY appears in the test title, but the test is never marked optional.
2. **Which resources are patched:** The test uses resources created earlier in the same testing session. Only if there are none of that type does it use up to 10 other ids: those of the IG's examples and those found by earlier read and search tests. These can be resources that were already on the server, and the test doesn't undo its changes.
3. **How many patches are tried:** At most 10 for each resource, starting with the last one in the IG or the tester's Bundle.
4. **Multi profile behavior:** Patches are chosen by resource type only. Profiles that share a type get the same patches.

## Known limits

1. **The change isn't checked.** The test trusts the server's status and doesn't check that the value really changed.
2. **One type at a time in the tester's Bundle.** If the Bundle has patches for another resource type, the test ends in an error. So does a Bundle with an entry that has no `request`.
3. **Only one patch format.** JSON Patch, XML Patch and FHIRPath Patch in XML aren't tested.
4. **Some IG examples stop the generator.** This can happen if a patch in the IG starts with an operation the generator doesn't support, such as `insert`, or if a transaction Bundle has an entry with no request or no resource.
