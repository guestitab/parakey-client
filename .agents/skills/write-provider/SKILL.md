---
name: write-provider
description: "Add or change a Parakey endpoint: the wire operation in the parakey-client gem, with VCR or WebMock specs."
---

# Write provider

## Choose where the change goes

- Wire calls, request shapes, retries, auth and response normalization live in this gem as
  `Parakey::<Resource>::<Action>`. Domain mapping, persistence, imports, jobs and the webhook controller live in
  the host app. A new or changed endpoint is a gem change; a new use of an existing endpoint is a host change.
- Load the `parakey` skill for the API behaviour facts before changing endpoints, pagination or event handling.

## Gem operation

Follow [AccessGrants::Create](../../../lib/parakey/access_grants/create.rb) for validation, request construction
and the normalized return value.

- Invoke a fresh instance. `Op.new.call(...)` returns a `Dry::Monads::Result`; `Op.new.call!(...)` raises on
  failure and returns the `Success` otherwise. Use `.value!` to extract its value.
- Validate arguments up front with `argument!`, one guard per line, before any network call. A refusal is a
  sentence the host can show as it is.
- `Parakey.request` owns the Faraday connection, retries, the `Access-Token` header and the `ApiError` wrap; an
  operation never builds its own client. A delete that tolerates a missing record passes
  `accepted_statuses: [404]`. A list operation takes `skip:` and `take:` and passes `page_params(skip, take)`, which
  refuses a non-positive `take` and builds `domainId`, `limit` and the 1-based `page`.
- Normalize the response inside the operation (snake_case keys; kinds and statuses from the
  `Parakey::AccessGrants` constants) so the host reads one shape. `Members::Index` returns raw wire items.
  `AccessGrants::Create` keeps the raw response under `metadata[:raw]` and `AccessEvents::Normalize` keeps
  the event under `metadata[:payload]`.
- A non-idempotent write sends once: the retry middleware retries only `get` and `delete`. After a failed write, `ApiError#unapplied?` separates "did not land"
  from "delivery unknown" — the host records an explicit state and reconciles by exact provider identity before
  retrying.
- Declare the public API in `sig/parakey.rbs`.

## Spec

Use the [creation spec](../../../spec/parakey/access_grants/create_spec.rb) for cassette-matching arguments,
`value_containing:` matchers and a WebMock connection failure that verifies the POST was sent once.

- Stack: RSpec + VCR + WebMock, offline. Mirror the source tree: `spec/parakey/<resource>/<action>_spec.rb`,
  cassettes in `spec/fixtures/cassettes/<wire-name>/...` (the cassette keeps the wire path's name, e.g.
  `access_keys/` for `AccessGrants`).
- Cover invalid arguments, the happy path against a cassette or an exact WebMock stub (status, body and
  content type mirror the transport), endpoint-specific responses such as an accepted 404 and the absence
  of retries on a POST. Keep shared status and `unapplied?` cases in `spec/parakey_spec.rb`.
- Cassette recording makes live Parakey calls and needs the owner's go-ahead first. An unmatched
  VCR interaction is evidence of request drift until a comparison of method, path, query, body and response
  envelope explains it. After authorized recording, keep only the interactions the spec uses. Replace the live
  token and domain id with `[PARAKEY_TOKEN]` and `[PARAKEY_DOMAIN_ID]`; the filters in `spec_helper` match
  test values only. Scrub real emails, names and unit identifiers before committing — this repo is public.

## Verify

```bash
bundle exec rspec spec/parakey/access_grants/create_spec.rb  # substitute the changed operation's spec
bundle exec rake   # spec + rubocop
```
