# parakey-client

A Ruby client for the [Parakey API](https://api.parakey.co/). Each endpoint is one operation class that returns a
[dry-monads](https://dry-rb.org/gems/dry-monads/) `Result`. The gem handles authentication, retries and response
normalization. Your app supplies the access token and domain ID, verifies webhook deliveries and persists
the results. Rails is not required.

[Guestit](https://guestit.se) built it and runs it in production.

Requires Ruby 4.0 or later.

## Installation

```ruby
# Gemfile
gem 'parakey-client'
```

Run `bundle install`. If your app does not use `Bundler.require`, load the client with `require 'parakey'`.

## Configuration

Configure the client once before the first request. The environment variable names below are examples;
the gem does not read them automatically. A real token reaches the live account.

```ruby
Parakey.configure do |config|
  config.access_token = ENV.fetch('PARAKEY_ACCESS_TOKEN')
  config.domain_id    = ENV.fetch('PARAKEY_DOMAIN_ID')
end
```

| Setting | Default | What it does |
| --- | --- | --- |
| `access_token` | `nil` | The account's static API token, sent as the `Access-Token` header. Parakey issues one per account; there is no OAuth minting and no token store. |
| `domain_id` | `nil` | The domain every list and member call scopes to (the `domainId` parameter). |
| `base_url` | `https://api.parakey.co/` | API root. |
| `timeout` | `nil` | Faraday request timeout in seconds. |

## Usage

Operations live under `Parakey::<Resource>::<Action>`. Build a fresh instance for every call:

```ruby
result = Parakey::AccessGrants::Index.new.call(skip: 0, take: 100)

if result.success?
  result.value!   # => [{ external_id: 'f163gXNFWc', recipient_email: '...', kind: 'regular', ... }]
else
  result.failure  # => a Parakey::Error or a Faraday::Error
end
```

`call` returns `Success(value)` or `Failure(error)`. `call!` raises the underlying error on failure but still
returns a `Success` on success. Use `call!.value!` to get the value directly.

The gem covers access grants (create, delete, index), accesses (`Keys::Index`), devices (`Locks::Index`, joining
the accesses that reach each device), members (index, destroy) and access events (`AccessEvents::Normalize`, which
maps one event-log item or webhook delivery to plain attributes).

### Pagination

Each index call returns one page. Keep `take` positive and advance `skip` by `take`: the wire page is
`skip.div(take) + 1`, so `skip: 50, take: 100` still requests page one. `Members::Index` returns the
provider's symbolized camelCase keys. `Keys::Index` defaults to enabled, API-accessible keys.
`Locks::Index` fetches the matching keys for each page of devices and maps `batteryStatus` to a percentage
(`high`/`medium`/`low`/`veryLow` → 100/75/50/25).

### Grants, keys and locks

An access key (a grant) points at an access (a reusable key) and a user. A key with both `startDate` and
`expirationDate` is time-controlled (`kind: 'tca'`); any other is permanent (`kind: 'regular'`). Creating a
time-controlled grant without the window, or a permanent one with one, is refused before any request.

The following **issues access**. Use the `external_id` from `Keys::Index` as `access_id`, not the device ID.

```ruby
start_date = Time.now.utc + 1.hour
grant = Parakey::AccessGrants::Create.new.call!(
  attributes: {
    access_id: ENV.fetch('PARAKEY_ACCESS_ID'),
    recipient_email: ENV.fetch('RECIPIENT_EMAIL'),
    kind: 'tca',
    start_date: start_date,
    end_date: start_date + 2.days
  }
).value!
```

Parakey upserts an access key by access, user and window: re-creating an identical grant resolves to the existing
key. Save `grant.fetch(:external_id)` for revocation. Before calling `AccessGrants::Delete` with
`attributes: { external_id: grant.fetch(:external_id) }`, check that no other active grant depends on that
key. Both grant and member removal treat an already-missing record (404) as success.

### Errors

| Class | Raised when |
| --- | --- |
| `Parakey::ArgumentError` | The arguments are unusable. Raised before any request, with a message the host can show as it is. |
| `Parakey::ApiError` | Parakey answered with an error status. `#status` holds the HTTP status. |
| `Parakey::Error` | The parent of the two above, also raised when no access token is configured. |

### Retries and delivery

GET and DELETE retry 429/502/503/504 and transport failures with backoff. POST is sent once. This includes
grant creation (`POST /access-keys`, no idempotency key) and member removal (`POST /members/delete`).
After a failed write:

```ruby
error.is_a?(Parakey::ApiError) && error.unapplied? # the write certainly did not take, so a retry is safe
```

Anything else (a server error, a timeout after the request left) leaves delivery unknown: read back before
retrying.

### Webhooks

Parakey POSTs event-log items to your webhook URL with the account's webhook key in the `?token=` query parameter.
Check the token against your stored webhook key using a constant-time comparison. Pass only the JSON body,
not the query parameters: the gem retains the entire item in `metadata[:payload]`.

```ruby
require 'json'

item = JSON.parse(request.body.read, symbolize_names: true)
Parakey::AccessEvents::Normalize.new.call(item: item)
# => Success({ external_id:, event_type:, occurred_at:, grant_external_id:, provider_lock_id:, access_id:, metadata: })
```

A delivery gets six attempts over about five hours and is then dropped, and Parakey disables a webhook after 10
failures in five days or 100 in a day. Dropped events can be recovered from `GET /event-logs`
(`Accept-Version: 2.0`), polling by `createdAt`. The host must fetch these events; the gem normalizes
individual items but does not poll the event log.

## Type signatures

The gem ships RBS for its public API in [sig/parakey.rbs](sig/parakey.rbs). `rbs collection install` picks it up from your
`Gemfile.lock`, so Steep sees it with no extra setup.

## Development

```sh
bundle install
bundle exec rake        # specs and RuboCop
bundle exec rspec       # specs only
bundle exec rubocop -A  # autocorrect; review every change
```

From the gem checkout, `bundle exec rspec spec/parakey/access_grants/create_spec.rb` exercises grant creation
using VCR and WebMock without real credentials. Recording a new cassette needs authorization and live
credentials. The [VCR filters](spec/spec_helper.rb) match the configured test values only. Check the token,
domain ID, emails, names and unit identifiers are scrubbed before committing — this repo is public.

## Releasing

1. Bump `Parakey::VERSION` in `lib/parakey/version.rb` and move the `Unreleased` notes in `CHANGELOG.md` under the
   new version.
2. Commit on `staging` and run `bundle exec rake`.
3. Run `gem signin` once per machine. The gem requires MFA, so every push asks for a one-time code.
4. Run `bundle exec rake release`. It builds `pkg/parakey-client-<version>.gem`, tags `v<version>`, pushes the
   branch and the tag, and pushes the gem to RubyGems.
5. Fast-forward `production` to the release tag.

## License

MIT. See [LICENSE](LICENSE).
