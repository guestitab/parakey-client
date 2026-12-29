# Repository Guidelines

`parakey-client` (module `Parakey`, `require 'parakey'`) is a host-agnostic Ruby client for the Parakey API,
extracted from Guestit's app and published on RubyGems. It has no Rails dependency; the host injects the
access token and the domain id via `Parakey.configure`. README is the public guide and holds the release steps.

## Structure

- `lib/parakey/client.rb` is the module-level wire API: `Parakey.connection`, `Parakey.request`, the retry policy,
  the `Access-Token` auth header and the `ApiError` wrap. `lib/parakey/operation.rb` is the monadic base (`#call`
  returns a Result, `#call!` raises on failure and `#call!.value!` extracts the success value).
- One operation per file in `lib/parakey/<resource>/<action>.rb`, namespaced `Parakey::<Resource>::<Action>`. The
  public API is declared in `sig/parakey.rbs`.

## Boundary

- Domain mapping and persistence stay in the host: it translates grants, locks and events onto its own models,
  which is host vocabulary. The gem speaks wire vocabulary plus its own normalized constants
  (`Parakey::AccessGrants::KIND_*`, `STATUS_*`).
- Credentials stay in the host: the access token, the domain id and the webhook key are injected or read from the
  host's own store. The webhook token check lives in the host's controller.
- Error reporting stays in the host: an operation returns `Failure(error)`; the host's operation wrapper decides
  what to report.

## Commands

- `bundle exec rake` runs the specs (offline, VCR-backed) and rubocop. `bundle exec rubocop -A` autocorrects: review
  every change.

## Coding style

- Operations: `Parakey::<Resource>::<Action>`, `include Parakey::Operation`, `def call(...)`, return
  `Dry::Monads::Result`, invoke with a fresh instance (`Op.new.call(...)` / `Op.new.call!(...)`).
- Validate arguments before any network call, one guard per line (e.g.
  `argument! 'Access ID is required.' if attributes[:access_id].blank?`).
- Keep all HTTP and response normalization in `Parakey`'s module functions and the operations; never leak wire
  decisions past the operation boundary.
- No `Rails`, no app constants: the gem stays framework-free (host injects config). ActiveSupport core extensions
  are fine.
- Parakey behaviour notes live in the `parakey` skill; load it before changing endpoints, pagination or event
  handling, and `write-provider` before adding or changing an endpoint.

## Testing

- Stack: RSpec + VCR + WebMock, offline against recorded cassettes in `spec/fixtures/cassettes`. A cassette folder
  keeps the wire name: `access_keys/` for `AccessGrants`.
- An operation spec sets `let(:result) { described_class.new.call(**args) }` and asserts through the
  `successful call` (`value:` or `value_containing:`) and `failed call` (`failure_class:`, optional `let(:message)`)
  shared examples.
- [spec_helper](spec/spec_helper.rb) sets fake credentials before each example. `[PARAKEY_TOKEN]` and
  `[PARAKEY_DOMAIN_ID]` are cassette placeholders, not configuration values.
- Mirror the source tree: `spec/parakey/<resource>/<action>_spec.rb`.
- Recording requires approval. The VCR filters match test values only. This repo is public: scrub the live token,
  domain ID, emails, names and unit identifiers before committing a cassette.

## Commits and pull requests

- Commits: short, imperative subject with a conventional prefix: `feat:`, `fix:`, `chore:`, `dev:`, `misc:`,
  `test:`, `docs:`. Use scoped subjects when useful (e.g., `feat(access-grants): …`).
- PR titles and bodies follow the `coexist` skill (github.com/Paul-Bob/coexist). `bundle exec rake` passes before review.
- `staging` is the default branch; `production` tracks released gems.
