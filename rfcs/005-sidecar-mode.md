# RFC 005: Sidecar mode with a Rails app

| Field | Value |
|-------|-------|
| Status | Accepted (founding period) |
| Author | Kevin Saison (KevinSaison) |
| Pull request | None (single maintainer, see RFC 000) |
| Roadmap release | v0.0.3 |
| Comment period opened | 2026-12-04 |
| Earliest decision date | 2026-12-18 (opening date plus 14 days) |

## Summary

A Fuchikoma process can run next to an existing Rails application, behind the
same reverse proxy, and serve some of its routes without a second sign-in and
without a copy of its data. The sidecar reads the Rails session cookie itself,
with keys that the Rails application exports once. It turns the session into a
`Fuchikoma::Scope` (RFC 003), and it reads and writes the Rails database through
the persistence layer (RFC 004), read-only on Rails tables by default. Rails
keeps signing users in and out; the sidecar never writes the Rails cookie, never
sees `secret_key_base`, and checks the origin of every request that changes
data. One gem, `fuchikoma-rails`, holds both halves: a Rails-side part that
exports the keys and answers a health check, and a Fuchikoma-side part that
reads the cookie and guards the request.

## Motivation

The requirements list the sidecar mode (F31) as the way a Rails team adopts
Fuchikoma without rewriting anything: keep Rails for what it does today, and put
the new, concurrent, real-time or heavy-I/O routes in Fuchikoma. That only works
if three things hold:

1. **One login.** A person signed in to the Rails application is signed in to the
   sidecar. Asking them to sign in twice ends the experiment.
2. **One database, without the risk.** The sidecar must see the users,
   organisations and sessions that Rails owns, but a bug in a new framework must
   not be able to damage tables that the Rails team maintains.
3. **One tenant rule.** The scope of RFC 003 must be built from the Rails
   session by the same rule that the Rails application uses, or the sidecar
   becomes the cross-tenant hole of the whole system.

Rails sessions are not a standard: the format is an internal detail of Active
Support and Action Dispatch. Reading it from another process is possible, and
this RFC checked it against the real classes, but it is only safe if the design
states exactly which formats are supported, refuses the rest, and gives the
Rails team a way to see that both sides still agree.

### Non-goals

- Signing a user in, out or up from the sidecar. Rails owns authentication,
  including passwords, multi-factor, OAuth, and sign-out.
- Replacing Rails' session, its `ActiveRecord` models or its migrations.
- Calling Rails code from Fuchikoma, or Fuchikoma code from Rails, in process.
  The two are separate Ruby processes.
- Subdomain routing, the path-and-subdomain adoption guide, and enqueuing jobs
  from one side to the other. They are outlined here so the first release does
  not close them off, and they get their own decisions in v0.5.0.
- Session stores other than the cookie store, and Devise or Warden sessions in
  v0.2.5. They are open questions.
- Authorization rules. The sidecar maps the user and the organisation to a
  scope; what a permission means is the application's.
- ActiveRecord as a Fuchikoma adapter. It is v0.8.0 and has its own RFC.

## Proposal

### Public interface

#### The picture

```
 browser ──► reverse proxy ──┬─► Rails app (Puma)     owns login, sessions
  cookie:                    │        │
  session_id, _app_session   │        ▼
                             └─► Fuchikoma (sidecar)  reads the cookie
                                      │               builds the Scope
                                      ▼
                             one database: Rails tables read-only,
                                           fuchikoma_* tables read-write
```

The proxy sends some requests to Rails and the others to Fuchikoma. The browser
sees one site. Both processes receive the same cookies, because they have the
same host name (see "Routing").

#### The Rails side

The Rails application adds the gem and runs one command, once and again after
every change of `secret_key_base`:

```
$ bin/rails fuchikoma:sidecar:keys
FUCHIKOMA_RAILS_KEYS=[{"signed":"...","encrypted":"..."}]
```

The command prints the keys that Rails derives from `secret_key_base` for its
cookies, and not the secret itself. It uses the application's own key
generator, so it follows the application's settings and no assumption of this
RFC about defaults can make it wrong. Both keys are base64 strings of 64 and 32
bytes. They are put in the environment of the sidecar, with the same care as
`secret_key_base` (see "Security and scopes").

Before printing anything the command checks the cookie settings and refuses,
with a message that names the setting, when the sidecar could not read the
cookies:

| Setting | Required value | Why |
|---------|----------------|-----|
| `config.action_dispatch.cookies_serializer` | `:json` or `:hybrid` | The sidecar never loads `Marshal` data from a cookie, and v1 does not read MessagePack. |
| `config.action_dispatch.use_authenticated_cookie_encryption` | `true` | v1 reads AES-256-GCM only, not the older AES-256-CBC format. |
| `config.action_dispatch.use_cookies_with_metadata` | `true` | The purpose and the expiry of a cookie live in the envelope that this setting turns on. Without it the sidecar could not check the purpose. |
| `config.action_dispatch.encrypted_cookie_cipher` | `aes-256-gcm` (the default) or unset | It is the only cipher v1 reads. |
| `ActiveRecord.default_timezone` | `:utc` | Rails tables are read with timestamps in UTC (RFC 004, `as_utc`). |

The command also takes the digest of the signed cookies from
`config.action_dispatch.signed_cookie_digest` (`SHA1` when unset) and prints it
as a second line, `FUCHIKOMA_RAILS_COOKIE_DIGEST=SHA1`. It is not
`cookies_digest`, which Rails uses only for its legacy CBC rotation. With the
environment variable `PREVIOUS_SECRET_KEY_BASE` set, the command adds a second
set of keys, derived from the old secret with the same settings, so that
sessions survive a rotation, and warns when the application has no
`cookies_rotations` for that secret (see "Rotating the secret").

The command also tells the team which forgery protection the application uses.
Rails main can check `Sec-Fetch-Site` alone, with no token stored in the session
(`protect_from_forgery using: :header_only`). An application on that strategy
has no `_csrf_token` for the sidecar to check, and sets `csrf: :origin_only`
(see "The request guard").

The health check is a Rack endpoint that the application mounts itself:

```ruby
# config/routes.rb
mount Fuchikoma::Sidecar::Health.new, at: "/_fuchikoma/health"
```

It answers `404` to every request unless `FUCHIKOMA_HEALTH_TOKEN` is set and the
request carries `Authorization: Bearer <token>`, compared in constant time. With
a valid token it answers JSON:

```json
{
  "v": 1,
  "rails": "8.0.2",
  "ruby": "3.4.1",
  "key_fingerprint": "5a1c0e9d77b2f340",
  "cookies": { "signed_cookie_digest": "SHA1", "cipher": "aes-256-gcm",
               "serializer": "json", "metadata": true,
               "same_site": "lax", "domain": null },
  "default_timezone": "utc"
}
```

The fingerprint is the first 16 hexadecimal digits of
`HMAC-SHA256(signed_key, "fuchikoma-sidecar-health v1" + "\0" + encrypted_key)`,
so it changes when either key changes. It identifies the pair without allowing
anything to be recovered from it. The route should be
reachable from the internal network only; the token is a second barrier.

The same gem adds one line to the Rails application at boot: it tells
`ActiveRecord::SchemaDumper` to ignore tables whose name starts with
`fuchikoma_`, so that `db/schema.rb` and `db/structure.sql` stay free of tables
that Rails does not own.

#### The Fuchikoma side

```ruby
require "fuchikoma/sidecar"

Fuchikoma.configure do |config|
  config.sidecar.keys           = Fuchikoma::Sidecar::Keys.from_env
  config.sidecar.cookie_digest  = ENV.fetch("FUCHIKOMA_RAILS_COOKIE_DIGEST", "SHA1")
  config.sidecar.session_id_cookie = "session_id"      # signed, Rails 8 generator
  config.sidecar.session_cookie    = "_myapp_session"  # encrypted cookie store
  config.sidecar.trusted_proxies   = %w[10.0.0.0/8 127.0.0.1/32]
  config.sidecar.allowed_origins   = %w[https://app.example.com]
  config.sidecar.login_url         = "/session/new"

  config.scope.id_type = :integer
  config.scope.resolver = lambda do |request|
    session_id = Fuchikoma::Sidecar.session_id(request)   # Integer, String or nil
    next nil unless session_id

    anonymous = Fuchikoma::Scope.new(request_id: request.id)
    session = RailsSessions.new(anonymous).find(session_id)
    next nil unless session # revoked in Rails: signed out

    member = Memberships.new(anonymous).find_by(
      user_id: session.user_id, organisation_id: organisation_from(request)
    )
    next nil unless member # not a member of that organisation

    Fuchikoma::Scope.new(
      user_id: session.user_id,
      organisation_id: member.organisation_id,
      request_id: request.id,
      permissions: member.permissions
    )
  end
end

class RailsSessions < Fuchikoma::Repository
  table :sessions
  global! reason: "Rails sessions are found by id before any organisation is known"
  readonly!
  column :created_at, as_utc: true
  column :updated_at, as_utc: true
end

class Memberships < Fuchikoma::Repository
  table :memberships
  global! reason: "membership is checked before the scope exists"
  readonly!
  column :created_at, as_utc: true
  column :updated_at, as_utc: true
end
```

The resolver is application code on purpose. The gem does not guess how an
organisation is chosen (session, subdomain, path, or a header set by a front
end) or what a permission is; RFC 003 already makes the resolver responsible for
the membership check, and this example shows it.

The gem provides the parts that must be exactly right:

- **`Fuchikoma::Sidecar.session_id(request)`** reads the signed cookie named by
  `session_id_cookie` and returns the identifier, or `nil`. It is the id that the
  Rails 8 authentication generator stores: the cookie holds the id of a row of
  the `sessions` table, which holds the `user_id`.
- **`Fuchikoma::Sidecar.session(request)`** reads the encrypted cookie named by
  `session_cookie` and returns the session hash, frozen, or `nil`. It gives
  access to the other things Rails keeps there, such as `_csrf_token`. It is not
  an identity source: a cookie-store session has no row behind it and cannot be
  revoked (see "Security and scopes"), so a resolver builds a scope from the
  `session_id` and its row, and not from a user id read out of this hash.
- **The request guard**, described under "Behaviour and errors", runs before the
  resolver for every request that changes data.
- **`Fuchikoma::Sidecar.login_redirect(request)`** builds the redirect to
  `login_url` with a `return_to` that is a path of this site and nothing else.

Both readers return `nil` for a cookie that is missing, forged, altered, expired,
for another purpose, or in a format they do not support. They never raise on
input from the client. The reason is emitted as the event
`fuchikoma.sidecar.session.rejected`, with one of `size`, `format`,
`signature`, `purpose`, `expired`, `decrypt`. A cookie that is simply absent
emits nothing. An application that needs the reason in the response is not
served by this API on purpose: the client learns nothing about why.

When the resolver returns `nil` the request is anonymous (RFC 003). Whether an
anonymous request may continue or must be redirected to `login_redirect` is the
decision of each action.

#### The database

The sidecar connects to the Rails database with its own credentials. RFC 004's
configuration applies, with these rules for a Rails database:

- A repository for a table that Rails owns is declared `readonly!`. A statement
  built through that repository that changes data raises `Persistence::ReadOnly`
  before it reaches the database. `readonly!` covers repository statements only:
  `access.raw` and a raw `execute` in a migration (RFC 004) are not tree nodes
  and it cannot see them. The `fuchikoma check` rules that flag raw access
  (RFC 003) apply, and the database role below is what stops them. Declaring a
  Rails table's repository without `readonly!` is a deliberate act that appears
  in review and in `fuchikoma describe`.
- Columns of type `timestamp without time zone`, which Rails uses, are declared
  `as_utc: true`, as RFC 004 requires, and the health check refuses a Rails
  application whose `default_timezone` is not `:utc`.
- Tables that Fuchikoma owns have the prefix `fuchikoma_`, including
  `fuchikoma_migrations` (RFC 004). The migration runner refuses a structured
  operation, such as creating a table or adding a column, on a table without that
  prefix. It does not inspect raw SQL, so migrations should run under a role that
  has rights on `fuchikoma_` tables only.
- The database role used by the sidecar has no more rights than the sidecar
  needs. `fuchikoma sidecar grants` prints, and does not run, the statements for
  PostgreSQL:

```sql
CREATE ROLE fuchikoma_app LOGIN;
GRANT USAGE ON SCHEMA public TO fuchikoma_app;
GRANT SELECT ON sessions, memberships TO fuchikoma_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON fuchikoma_reports TO fuchikoma_app;
GRANT USAGE ON SEQUENCE fuchikoma_reports_id_seq TO fuchikoma_app;
```

  The printed text lists the tables named in the application's repositories: a
  `SELECT` grant for each `readonly!` repository, `SELECT, INSERT, UPDATE,
  DELETE` for each writable one, the sequences of the tables that can be
  written, and `USAGE` on the schema. Running migrations needs `CREATE` on the
  schema, which PostgreSQL 15 and later does not give to every role, so the text
  names it for the migration role only. The command also prints, as a comment,
  the `REVOKE ... FROM PUBLIC` that the team may need on the Rails tables if its
  database grants rights to everyone. It prints nothing for a table that no
  repository names. SQLite has
  no roles, so for SQLite the protection is `readonly!` alone, and the guide says
  so.

The database is the second line of defence. `readonly!` is checked by the
framework and the grants by the database, so a mistake in one does not damage
the Rails tables.

#### The health check from the Fuchikoma side

```
$ fuchikoma sidecar check --rails-url http://rails.internal:3000
PASS  health endpoint answers
PASS  key fingerprint matches
PASS  cookie digest, cipher and serializer match
PASS  Rails default_timezone is utc
PASS  sessions: readable by the sidecar role
PASS  users: not writable by the sidecar role
FAIL  memberships: writable by the sidecar role (declared readonly!)
```

The command reads the token from `FUCHIKOMA_HEALTH_TOKEN`. It compares the
fingerprint and the cookie settings of both sides, checks that the tables named
by the repositories exist, and, on PostgreSQL, uses `has_table_privilege` to
check that each `readonly!` table is in fact not writable by the role. That
function reports the effective privilege, including what the role gets through
`PUBLIC` and through membership of other roles. It exits
with `0` when everything passes and `1` otherwise, so it can run in a deployment
pipeline and after each Rails release.

#### Routing

In v0.2.5 the proxy sends chosen paths to Fuchikoma and leaves the rest to Rails:

```nginx
location /reports/ {
  proxy_pass http://127.0.0.1:9292;
  proxy_set_header Host $host;
  proxy_set_header X-Forwarded-Proto $scheme;
  proxy_set_header X-Forwarded-For $remote_addr;   # replaces, never appends
  proxy_set_header X-Request-Id $request_id;
}
location / { proxy_pass http://127.0.0.1:3000; }
```

Fuchikoma sees the original path, so nothing needs to be rewritten, mounted or
stripped. Both processes share the host name, so the browser sends the same
host-only cookies to both and no cookie setting changes in Rails. The headers
`X-Forwarded-*`, `X-Request-Id` and `Host` are honoured only when the connection
comes from an address in `trusted_proxies`; this RFC thereby defines the "trusted
proxy" that RFC 003 mentions for the request id. Anything else is ignored, and
the sidecar uses the address of the socket and its own host.

Subdomain routing (`app.example.com` for Rails and `reports.example.com` for
Fuchikoma) needs Rails to set the cookie `domain`, which also hands the session
cookie to every other subdomain. It is outlined in the open questions and decided
in v0.5.0.

#### Signatures

```rbs
module Fuchikoma
  module Sidecar
    class Error < StandardError
    end
    class ConfigurationError < Error
    end

    class Keys
      def self.new: (signed: String, encrypted: String) -> Keys
      def self.from_env: (?Hash[String, String] env) -> Array[Keys]
      attr_reader signed: String
      attr_reader encrypted: String
      def fingerprint: () -> String
    end

    class Configuration
      attr_accessor keys: Array[Keys] | Keys
      attr_accessor cookie_digest: String
      attr_accessor session_id_cookie: String?
      attr_accessor session_cookie: String?
      attr_accessor trusted_proxies: Array[String]
      attr_accessor allowed_origins: Array[String]
      attr_accessor login_url: String
      attr_accessor csrf: :rails_token | :origin_only
    end

    def self.session_id: (Fuchikoma::Request request) -> (Integer | String)?
    def self.session: (Fuchikoma::Request request) -> Hash[String, untyped]?
    def self.login_redirect: (Fuchikoma::Request request) -> Fuchikoma::Response

    class Health
      def initialize: (?token: String?) -> void
      def call: (Hash[String, untyped] env) -> [Integer, Hash[String, String], Array[String]]
    end
  end
end
```

### Behaviour and errors

#### What the sidecar reads

The formats below are the ones the gem reads, and nothing else. They come from
the source of Action Dispatch and Active Support, and a reference reader written
for this RFC was tested against cookies produced by the real
`ActiveSupport::MessageVerifier` and `MessageEncryptor`. The reader is kept in
[`005-sidecar-mode/sidecar_reader.rb`](005-sidecar-mode/sidecar_reader.rb) as a
probe, like the one of RFC 001, and is not the implementation.

| | Signed cookie (`session_id`) | Encrypted cookie (session) |
|-|------------------------------|----------------------------|
| Key | PBKDF2, 1,000 iterations, salt `signed cookie`, 64 bytes | PBKDF2, 1,000 iterations, salt `authenticated encrypted cookie`, 32 bytes |
| Form | `base64(envelope)--hex(HMAC(digest))` | `base64(ciphertext)--base64(iv)--base64(tag)` |
| Cipher | HMAC with the digest from `cookie_digest` | AES-256-GCM, empty authenticated data |
| Envelope | JSON `{"_rails":{"message": base64(JSON value), "exp": ISO 8601 or null, "pur": "cookie.<name>"}}` | The same envelope, as the encrypted plaintext |

The reader's rules:

- The cookie is at most 4,096 bytes, the browser limit. A larger value is
  refused before any work.
- The signature or the tag is verified before anything is parsed, in constant
  time, and the signature must be lower-case hexadecimal exactly as Rails writes
  it. With several keys, each is tried, newest first.
- The purpose must equal `cookie.` followed by the cookie name, so a value
  copied from another cookie is refused. The expiry, when present, is checked
  against the clock.
- JSON is parsed with a nesting limit of 8, without `create_additions` and
  without `NaN`. Nothing is ever unmarshalled or evaluated, and Base64 is decoded
  strictly.
- The decoded value of `session_id` must be an Integer or a String that follows
  the identifier rule of RFC 003 for the configured `id_type`. Another type is
  refused as `format`.
- The reader does not set, renew or delete any cookie.

The key derivation is done once, in Rails, so the sidecar does no PBKDF2 at run
time: reading a cookie costs one HMAC or one AES-GCM operation, a few
microseconds, in the loop thread.

#### The request guard

A browser sends cookies with every request, including those started by another
site. For every request whose method is not `GET`, `HEAD` or `OPTIONS` and that
carries a Rails cookie, the guard runs before the resolver:

1. **Origin and fetch metadata.** If `Sec-Fetch-Site` is present it must be
   `same-origin`; any other value is refused (a mode for `same-site`, needed by
   subdomains, is decided in v0.5.0). If the `Origin` header is present it must be one of
   `allowed_origins`, or, when the list is empty, the origin that the request
   addressed (scheme from `X-Forwarded-Proto` and host from `Host`, both only from
   a trusted proxy). `Origin: null` is refused. When there is no `Origin`, the
   `Referer` must have an allowed origin; otherwise the request is refused.
2. **Token.** When `csrf` is `:rails_token`, which is the default when
   `session_cookie` is set and `:origin_only` otherwise, the header `X-CSRF-Token` must carry a token that
   matches the `_csrf_token` of the session cookie, under the rule Rails uses.
   Rails stores a random 32-byte value (URL-safe base64, no padding) and sends
   each page a masked copy: 32 random bytes followed by the XOR of those bytes
   with the value. The guard decodes the header, accepts 64 bytes, unmasks them,
   and accepts the result when it equals the stored value or its Rails
   "global" form, `HMAC-SHA256(value, "!real_csrf_token")`. A token of 32 bytes
   is accepted only when it equals the stored value. Comparison is in constant
   time and any other length is refused. `csrf: :origin_only` skips this step. It
   is the setting for an application that uses Rails' `:header_only` protection,
   which stores no token, and for one that has no cookie store session. Step 1
   always runs.
3. A refused request gets `403` with a problem document (RFC 002) whose `type`
   is `urn:fuchikoma:problem:sidecar-origin` or
   `urn:fuchikoma:problem:sidecar-csrf`, and no detail. The event
   `fuchikoma.sidecar.guard.rejected` records the reason, the path and the
   request id, and never a cookie or a token.

Requests without any Rails cookie are not checked, because they carry no ambient
credential. They are anonymous.

The token is read from the header only. A classic HTML form that posts a hidden
`authenticity_token` field is not accepted in v0.2.5, and is an open question.

#### Errors and what the client sees

| Situation | Result |
|-----------|--------|
| No cookie, or a cookie the reader refuses | Anonymous scope. The event says why (see above). |
| The session row is gone (signed out, revoked in Rails) | Anonymous scope on the next request. |
| The user is not a member of the organisation asked for | The resolver returns `nil`: anonymous, and an action that needs a user answers as it does for anyone else. |
| The resolver raises, or the database is down | `500`, no action runs, as RFC 003 requires. Never an anonymous fallback. |
| Origin or token refused | `403`, problem type `sidecar-origin` or `sidecar-csrf`. |
| `Keys` missing or malformed at boot | `Fuchikoma::Sidecar::ConfigurationError`, and the process does not start. |
| A write through a `readonly!` repository | `Persistence::ReadOnly`, `500` (RFC 004). |
| The health check fails | The command exits with `1`. The sidecar keeps running. |

Signing out in Rails deletes the `sessions` row, and the sidecar looks the row up
on every request, so a revoked session stops working at once and nothing is
cached. This holds for the `session_id` path only. A cookie-store session has no
row, and Rails sign-out only clears the browser's copy, so a copied cookie stays
valid until the secret changes. This costs one statement per request, through the pool of RFC 004, and
the fiber yields while it waits. The row lookup is the reason the cookie alone is
not enough: a copy of a valid cookie works only as long as the row exists.

#### Rotating the secret

When the Rails team changes `secret_key_base`, it first configures
`config.action_dispatch.cookies_rotations` in Rails for the old secret, because
without it Rails itself stops reading the old cookies and every user is signed
out. It then runs the export command with `PREVIOUS_SECRET_KEY_BASE` set to the
old value and deploys the two key sets to the sidecar, newest first. Rails then
starts using the new secret and keeps reading cookies made with the old one. When the
old cookies have expired or been replaced, the old key set is removed. The health
fingerprint is the one of the newest key set.

#### What the sidecar does for the Rails scope format

The scope that the sidecar builds is an ordinary RFC 003 scope. To pass one
across the boundary, for example into a job that Rails will run later, the format
is `Scope#to_h` version 1. v0.2.5 does not send jobs in either direction. The
roadmap (v0.5.0) adds helpers for it, on the same rule as RFC 003: the payload is
trusted storage, not something to read from a request.

## Impact

### Concurrency

- Reading a cookie is CPU work of a few microseconds with no waiting, and stays
  in the loop thread. The keys are derived once, by Rails.
- The `sessions` and membership lookups wait on the database, so they yield the
  fiber (RFC 001, RFC 004). They run in the request's own fiber and use the same
  pool as the action, so a sidecar under load is limited by its pool and not by
  a second one.
- The reader and the guard keep no state between requests and are safe to call
  from any fiber. Nothing is put in `Fiber[]` or in a global.
- `fuchikoma sidecar check` uses blocking HTTP and database calls and runs before
  or after the server, not in it.

### Security and scopes

| Threat | Defence |
|--------|---------|
| A forged or altered cookie | Signature or authentication tag checked first, in constant time, with a strict format. |
| A value copied from another cookie | The purpose `cookie.<name>` is checked. |
| A replayed `session_id` cookie after sign-out | The session row is read on every request. A cookie-store session alone has no row, so it is not accepted as identity. |
| Deserialization attacks | JSON only, with a nesting limit. `Marshal` and MessagePack are refused at export and at read time. |
| Cross-site request with the user's cookie | The origin check, `SameSite` set by Rails, and the CSRF token. |
| The sidecar damages Rails tables | `readonly!`, a database role with `SELECT` only, and the check that compares the two. |
| The sidecar is used to reach another organisation's data | RFC 003 scopes every query once the scope exists. The membership check that decides the scope is in the application's resolver, which the gem does not provide (see the limits). |
| A client sets `X-Forwarded-*` or `X-Request-Id` | Honoured only from a trusted proxy address. |
| An open redirect after login | `return_to` must be a path of this site: it starts with `/`, not `//`, and has no backslash or control character. |
| Keys in logs or events | Events carry reasons and ids, never a cookie, a token or a key. The `Cookie` header is not logged. |
| Keys mixed up between environments | The health fingerprint and the `check` command. |

Limits, stated plainly:

- **The exported keys can forge Rails cookies.** Anyone who has the signed key
  can sign a `session_id` cookie for any row id, and ids are often sequential;
  anyone who has the encrypted key can write any session. The keys do not reveal
  `secret_key_base`, because the derivation is one-way, but they must be stored
  and rotated like it. A compromise of the sidecar process is a compromise of the
  Rails sessions, and the design does not remove that, because a symmetric format
  cannot be verified without the key that creates it. The alternative that does
  remove it is described below.
- The check that a user belongs to an organisation is in the resolver, which is
  the application's code. A resolver that skips it, or reads the organisation
  from the client without checking, defeats the tenant rule. RFC 003's rules and
  the review are the protection.
- `readonly!` and the grants protect the Rails tables from the sidecar. Nothing
  in this RFC protects the `fuchikoma_*` tables from Rails.
- This is the Rails cookie store only. An application that keeps sessions in a
  database or a cache and sends only an opaque id gets no support in v0.2.5.
- The formats are those of Rails main (8.2.0.alpha) at the time of writing. They
  must be checked against the stable branches that are supported, in the
  implementation. The same goes for two Active Record details not read while
  writing this RFC: `ActiveRecord::SchemaDumper.ignore_tables` and
  `ActiveRecord.default_timezone`. Criterion 8 tests the first.
- The sidecar and Rails must agree on the clock to within the usual skew when a
  cookie carries an expiry. The `session_id` cookie of the Rails 8 generator is
  permanent (20 years), so this matters little in practice. The cookie-store
  session usually has no expiry.

### Dependencies

No new runtime dependency for the core. The Fuchikoma side of the gem uses
`openssl`, `json` and `time`, which ship with Ruby, and avoids the `base64`
library, which is a bundled gem and no longer a default one since Ruby 3.4,
by using `Array#pack` and `String#unpack1`. The Rails side uses Rails, which is
already there. The gem depends on `fuchikoma` for the Fuchikoma side, which a
Rails application installs but does not load. `DEPENDENCIES.md` gets an entry
for the gem in the commit that creates it.

### Compatibility

- Supported Ruby: 3.4 and later. Supported Rails in v0.2.5: the stable release
  current at that time, named in the release notes and used by criteria 1 to 14;
  v0.5.0 adds 8.0 and 8.1 to the tested matrix, as the roadmap says.
- This is a new gem, so nothing existing breaks. The names `Fuchikoma::Sidecar`,
  the configuration keys, the event names and the guard's error codes are public
  API from v0.2.5.
- The namespace is `Fuchikoma::Sidecar`, not `Fuchikoma::Rails`, so that a
  constant lookup of `Rails` inside Fuchikoma code never lands on the gem instead
  of the framework.
- The key export format is versioned by its variable names. A change of format
  gets a new name and the old one keeps working for one minor release.
- Effect on the roadmap. v0.2.5 covers reading the Rails session, the database
  connection, the gem with the export command and the health check, the example
  application and the end-to-end test. This RFC moves "safe read-only mode for
  Rails tables" from v0.5.0 to v0.2.5, because shipping write access first and
  the protection later is the wrong order. v0.5.0 keeps subdomain and path routing
  modes beyond the single mode here, jobs in both directions, and the adoption
  guide. The roadmap should be updated when the RFC is accepted.

## Acceptance criteria

Criteria 1 to 14 are met in v0.2.5; 15 to 17 in v0.5.0.

1. The reference reader reads the signed `session_id` and the encrypted session
   cookies produced by the real Active Support classes, for both key-generator
   digests (SHA1 and SHA256) and both cookie digests, with and without an
   expiry, and with a key set of one and of two entries.
2. It returns `nil` and the right reason for a cookie that is altered, truncated,
   expired, of another purpose, of the wrong size, signed with another key or in a
   format it does not read. A fuzz test of at least 1,000 mutated cookies never
   raises and never returns a value other than the original.
3. A signature in upper case, a nesting deeper than 8, a `NaN`, a value of
   another identifier type and a payload that asks for object creation are all
   refused.
4. `bin/rails fuchikoma:sidecar:keys` prints keys that the reader accepts for a
   cookie issued by a running Rails application of the supported version. It
   refuses, naming the setting, a `:marshal` serializer, MessagePack, CBC
   encryption, `use_cookies_with_metadata` set to `false` and a non-UTC
   `default_timezone`. An application whose `signed_cookie_digest` is `SHA256`
   works end to end.
5. The health endpoint answers `404` without the token, with a wrong token and
   when no token is configured; with the right token it answers the document
   above. `fuchikoma sidecar check` fails when the fingerprint (either key), the
   signed cookie digest, the cipher or the time zone differ.
6. On PostgreSQL, the check fails when the role can write a table declared
   `readonly!`, and passes when the grants printed by `fuchikoma sidecar grants`
   have been applied. The printed grants never name a table that no repository
   uses.
7. A write through a `readonly!` repository raises before reaching the adapter.
   A structured migration operation on a table without the `fuchikoma_` prefix is
   refused. `fuchikoma check` flags `access.raw` and raw `execute` calls.
8. After the gem is loaded, a schema dump of the Rails application contains no
   table that starts with `fuchikoma_`.
9. The guard refuses, with `403` and no cookie or token in the event, a `POST`
   with a foreign `Origin`, with `Origin: null`, with neither `Origin` nor an
   allowed `Referer`, with a `Sec-Fetch-Site` other than `same-origin`, and,
   under `:rails_token`, with a missing or wrong `X-CSRF-Token`. It accepts a
   masked token, an unmasked 32-byte token and the global token produced by
   Rails' own algorithm, and refuses every other length.
10. `X-Forwarded-Proto`, `X-Forwarded-For`, `Host` and `X-Request-Id` are used
    only from an address in `trusted_proxies`.
11. `login_redirect` accepts a `return_to` that is a path of this site and
    replaces anything else, including `//host`, `/\host`, an absolute URL and a
    value with a control character, with `/`.
12. End to end, with a real Rails application, the example `examples/rails-sidecar`
    and a proxy: a user who signs in through Rails reaches a Fuchikoma route as
    the same user and organisation; after sign-out in Rails the next Fuchikoma
    request is anonymous; a user who is not a member of the organisation gets an
    anonymous scope; a write to a Rails table fails.
13. No event, log line or exception message produced by the gem contains a
    cookie value, a token or a key. A test greps the output of the end-to-end run
    for them.
14. The gem loads in a Rails application without loading the Fuchikoma runtime,
    and loads in a Fuchikoma process without Rails.
15. Rails 8.0 and 8.1 pass criteria 1 to 5 and 12.
16. A subdomain mode, if accepted, sets and documents the cookie `domain`, and
    the guide states what that exposes.
17. A job enqueued on one side is read on the other through `Scope#to_h` version
    1, with the same validation as `Scope.load`.

## Drawbacks

- The sidecar depends on formats that Rails does not promise to keep. A Rails
  release can change them, which the health check and the end-to-end test are
  there to catch, but it is a maintenance cost that does not end.
- The exported keys are as sensitive as `secret_key_base` for cookie forgery, as
  the limits above say.
- One more statement per request to find the session, and one for the
  membership. Caching them would save time and lose instant sign-out.
- The Rails team must run a command and copy keys, and again at each rotation.
- Declaring read-only repositories for every Rails table that the sidecar reads is
  verbose. It is the point, but it is a cost.
- The gem is installed in the Rails application and drags the `fuchikoma` gem
  into its lock file, although it does not load it.
- Only the cookie store and the Rails 8 authentication layout are supported at
  first. Devise applications, a large part of the Rails world, wait.
- A bug in the resolver of an application is a cross-tenant leak, and the sidecar
  adds a second place where it can be written.

## Alternatives considered

- **Share `secret_key_base` with the sidecar.** It is the simplest, and Fuchikoma
  would not need the export command. It gives the sidecar everything that the
  secret protects, including `ActiveStorage` URLs, message verifiers and any
  other purpose derived from it. Exporting two derived keys limits that.
- **Call Rails for every request**, such as an `auth_request` to a Rails
  endpoint that answers the user and the organisation. Rails stays the only
  reader of its cookies and no key leaves it. It adds a network hop to every
  request, couples the sidecar's availability to Rails' and makes a slow Rails
  slow everything. It remains a good fit for a team that cannot share keys, and
  is an open question as a second mode.
- **A header set by the proxy that the sidecar trusts** (`X-User-Id`). It is
  fast, and one mistake in the network lets anyone become any user. The
  asymmetric scope cookie below avoids that.
- **A scope cookie that Rails signs with an asymmetric key** (Ed25519), which the
  sidecar verifies with a public key. A compromised sidecar could then read
  scopes but not forge them, which no symmetric design offers. It needs a Rails
  change at sign-in time and a way to revoke it, and it does not read the cookie
  that exists today. It is the likely answer if the risk above proves too high,
  and it is an open question.
- **Replace the Rails session with a standard token** such as a JWT. It changes
  the Rails application, which is what the sidecar mode is meant to avoid.
- **Make Fuchikoma handle sign-in itself and have Rails read its cookie.** It
  reverses the direction of the dependency, and puts the new component in front
  of the established one.
- **Load Active Record or Active Support in the Fuchikoma process** to read the
  cookie. It would reuse the real code, and bring Rails' dependencies, its
  autoloading and its thread assumptions into the process that RFC 001 keeps
  small. The reference reader is about 60 lines and is tested against the real
  classes.
- **Write to Rails tables by default**, as the first roadmap draft did for
  v0.2.5. Rejected for the reason given under "Compatibility".
- **Do nothing**, and tell Rails teams to rewrite or to run two logins. It is
  honest and it ends the adoption story.

## Open questions

- Should the sidecar offer an `auth_request` mode, where Rails answers for each
  request, for teams that will not share keys?
- Is an Ed25519-signed scope cookie, issued by Rails at sign-in, worth its extra
  work in Rails, given that it removes the forgery risk of shared keys?
- Which of Devise and Warden, and which other stores (Active Record session
  store, Redis), should be read next, and should the reader be pluggable?
- Should the CSRF token be accepted from a form field, which needs the body to be
  parsed before the schema, or only from the header?
- Should the sidecar cache the session row for a few seconds, trading instant
  sign-out for fewer statements?
- Should the two gems be separate, `fuchikoma-rails` for Rails and
  `fuchikoma-sidecar` for Fuchikoma, so that the Rails lock file stays small?
- For subdomains, is a cookie `domain` acceptable at all, given that it exposes
  the session to every subdomain and to cookie tossing, and should the `__Host-`
  prefix be recommended instead for path mode?
- Should the export command read the keys from Rails credentials or push them to
  a secret manager, rather than print them?
- Should `fuchikoma sidecar grants` also support MySQL and MariaDB, which Rails
  supports?
- Should a user who is signed in to Rails but not a member of the organisation
  get `403` rather than an anonymous scope?
- Should the health fingerprint cover every key in a rotation and not only the
  newest?
- Should Rails tables that use UUID primary keys and `id_type: :string` be
  detected by the check?

## Unresolved objections

None yet.

## Decision

| Field | Value |
|-------|-------|
| Outcome | Accepted (founding period) |
| Date | 2026-12-04 |
| Decided by | Kevin Saison (founding maintainer) |
| Votes | 1 for, 0 against |

**Reasons:** It settles the sidecar design before the demo is built. It was
accepted before the earliest decision date above: the 14-day comment period did
not run. Nobody else commented. The decider is also the author, and declares no
employer interest.
