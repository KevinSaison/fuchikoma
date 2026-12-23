# RFC 003: Scope object and the explicit unscoped escape hatch

| Field | Value |
|-------|-------|
| Status | Accepted (founding period) |
| Author | Kevin Saison (KevinSaison) |
| Pull request | None (single maintainer, see RFC 000) |
| Roadmap release | v0.0.3 |
| Comment period opened | 2026-12-02 |
| Earliest decision date | 2026-12-16 (opening date plus 14 days) |

## Summary

Every request gets one immutable `Fuchikoma::Scope` that says who is asking, for
which organisation, under which request id and with which permissions. The
router creates it, and every later layer receives it as an ordinary argument:
actions, repositories, jobs and channels. A repository bound to a scope adds the
organisation and owner conditions to every query by itself, and fills them in on
every insert. Reading data without a scope is an error. The one way around it is
`Fuchikoma::Scope.unscoped(reason:)`, which needs a written reason, is limited
to a block and to the fiber that opened it, and is logged each time. The scope
is never stored in `Fiber[]`, in a thread variable or in a global.

## Motivation

Broken access control is the most common risk in web applications. In most Ruby
frameworks, filtering by tenant or by owner is something each query must
remember to do. One forgotten `where(organisation_id: ...)` shows one customer's
data to another, and nothing fails: the code works, the tests pass, and the leak
is found later. The requirements document makes this the fifth gap Fuchikoma
targets and states the principle: "Secure by construction. The scope is part of
every request, query and job; leaving it out is a deliberate, logged act" (F8,
design principle 4, key decision 3). Phoenix 1.8 shows that passing a scope
explicitly makes the safe path the short one.

The design has to settle questions that every later feature depends on:

- what a scope contains, and who is allowed to create one;
- how it travels, given RFC 001: one loop thread, many fibers, a thread pool for
  blocking work, and `Fiber[]` storage meant for observability data only;
- what a repository does with it, so that a query without a scope cannot run;
- what the escape hatch looks like, so that using it is rare, visible and
  reviewable;
- how it crosses a process boundary, as a job payload or as the shared scope of
  a Rails sidecar.

A throwaway prototype written for this RFC checked the main mechanisms on Ruby
3.4: an immutable `Data` object, repositories that add the conditions and refuse
a missing scope, an unscoped handle that fails when used from another fiber or
thread, and a static rule built on Prism. The results are quoted where they
matter.

### Non-goals

- Authentication: how a request proves who it is comes in v0.4.2. This RFC only
  defines where the result goes.
- Authorization policies (F17, v0.4.4). They are attached to scopes, but a
  scope only carries permission names. It does not decide anything.
- The repository interface, queries, adapters and connection pools: RFC 004.
  This RFC defines only what a repository must do with a scope.
- Sidecar mode and how a Rails app shares its session: RFC 005. This RFC defines
  the format that crosses the boundary, not how Rails produces it.
- Database-level isolation, such as PostgreSQL row-level security, a schema for
  each tenant or a database for each tenant. They can complement this design and
  are listed as an open question.
- Protection against hostile code running inside the process. See "Security and
  scopes".

## Proposal

### Public interface

#### The scope

```ruby
scope = Fuchikoma::Scope.new(
  user_id: 42,
  organisation_id: 7,
  request_id: "req_5f0c1e9a47d2b8e61c3a",
  permissions: %w[books.read books.write]
)

scope.user_id          # => 42
scope.organisation_id  # => 7
scope.permit?("books.write") # => true
scope.frozen?          # => true
```

A scope is a frozen value made of four parts:

| Part | Type | Meaning |
|------|------|---------|
| `user_id` | Integer, String or `nil` | The signed-in user. `nil` when the request is anonymous. |
| `organisation_id` | Integer, String or `nil` | The organisation, or tenant, the request acts for. |
| `request_id` | String | Identifies the request in logs, traces and jobs. |
| `permissions` | frozen Set of Strings | Permission names granted to this user in this organisation. |

A scope holds identifiers, not records. A record cannot be serialized safely,
can be stale, and drags the database layer into the scope. Loading the user is a
repository call, made with the scope.

Identifiers have one type for the whole application, chosen once with
`config.scope.id_type` (`:integer`, the default, or `:string`). The other type is
rejected, so `7` and `"7"` can never name one tenant. An integer id is between 1
and 2^63 - 1. A string id has 1 to 128 characters among letters, digits, `_` and
`-`, and starts with a letter or a digit. An id is a value: it is never used to
build an SQL identifier, a schema name or a cache prefix. A `request_id` follows
the string rule. A permission is a String or a Symbol that matches
`\A[a-z0-9_.:*-]{1,64}\z`, and a scope holds at most 256 of them.

`Scope.new` checks every part and raises `ArgumentError` for an invalid one.
There is no setter and no general copy method: the only way to derive a scope is
`with_organisation`, below. `Scope.allocate` is undefined and a scope refuses
`Marshal`, so no scope exists that skipped the checks.

#### Where the scope comes from

The router creates the scope before any application code runs, with a resolver
that the application provides:

```ruby
Fuchikoma.configure do |config|
  config.scope.resolver = lambda do |request|
    session = Sessions.find(request.cookies["session"])
    next nil unless session # anonymous

    Fuchikoma::Scope.new(
      user_id: session.user_id,
      organisation_id: session.organisation_id,
      request_id: request.id,
      permissions: session.permissions
    )
  end
end
```

- The resolver runs in the request's fiber and may wait on the network or the
  database, which yields the fiber as RFC 001 describes.
- When the resolver returns `nil`, the request gets an anonymous scope: no user,
  no organisation, no permission, and the request id.
- When the resolver raises, the request fails with a `500` and no application
  code runs. It never falls back to an anonymous scope, because an error in
  authentication must not look like "nobody is signed in".
- The request id comes from the `X-Request-Id` header only when the header is
  valid (rule above) and the request came through a trusted proxy. Otherwise the
  router generates `req_` followed by 20 hexadecimal digits.
- A scope is never built from a client-controlled value, such as a header or a
  body field, without a verification step. RFC 005 defines that step for the
  sidecar.
- The resolver is responsible for checking that the user belongs to the
  organisation, and for the permissions the user has in it. This holds for every
  way an organisation can be chosen, such as a session, a subdomain or a path.
- The resolver must return a `Scope` or `nil`. Anything else, and a scope whose
  `request_id` differs from `request.id`, raises, and the request gets a `500`.

#### How the scope travels

Actions receive the scope as a keyword argument, and create their repositories
from it:

```ruby
class ListBooks < Fuchikoma::Action
  def call(input, scope:)
    Books.new(scope).where(status: input[:status])
  end
end
```

There is no `Fuchikoma::Scope.current`, no thread variable and no `Fiber[]` key
that holds a scope. Code that needs the scope takes it as an argument. A block
passed to `Runtime.spawn` or `Runtime.offload` can use the scope through a local
variable like any other value, because the scope is immutable and safe to share.

Actions and repositories are created for each request. One loop thread serves
every request, so a repository kept in a constant, a class variable or a
long-lived object would serve the first request's organisation to all the
others. Any cache of query results includes the organisation id in its key.

#### Repositories

A repository declares how it uses the scope. The full repository interface is
RFC 004. Here is what this RFC requires of it:

```ruby
class Books < Fuchikoma::Repository
  scope_by tenant: :organisation_id
end

class Notes < Fuchikoma::Repository
  scope_by tenant: :organisation_id, owner: :user_id
end

class Countries < Fuchikoma::Repository
  global! reason: "reference data shared by every organisation"
end
```

| Declaration | Reads, updates and deletes | Inserts |
|-------------|----------------------------|---------|
| `tenant: column` | Add `column = scope.organisation_id`. | Set `column` from the scope. |
| `owner: column` | Add `column = scope.user_id`. | Set `column` from the scope. |
| `global!` | No condition. | No value set. |

Rules:

- Every repository class must declare `scope_by` or `global!`. `scope_by` needs
  at least one column and rejects `nil`. A subclass inherits the declaration of
  its parent, and may declare again. The boot check (`Fuchikoma.check!`) lists
  every subclass of `Fuchikoma::Repository` that declares neither, and the first
  call to `new` on such a class raises.
- `global!` needs a `reason`, a String literal, which `fuchikoma describe` prints
  once that command exists. A table that every organisation shares is an
  explicit choice, not a default.
- `Books.new(scope)` is the only way to get a repository, and it needs a scope
  even when the repository is `global!`. There is no class method that queries,
  so a query without a scope cannot be written.
- Every reference to a scoped table in a query gets its condition: the main
  table, a join (in its `ON` clause, so an outer join stays correct), a
  subquery, a common table expression, each branch of a union, and the source of
  an `INSERT ... SELECT`. The conditions are combined with `AND` outside whatever
  the caller wrote, so a structured `or` cannot widen the result. This covers
  the structured query API of RFC 004. A raw SQL fragment is not rewritten, and
  is covered only by the `scope/raw-access` rule.
- Loading an association goes through the repository of the target table, bound
  to the same scope.
- A bulk insert sets the tenant and owner columns on every row. An upsert must
  name the tenant column in its conflict target, otherwise it raises, so a
  request cannot overwrite the row of another tenant that has the same key.
- A foreign key to another scoped table is checked through the target's
  repository, bound to the same scope, before the write. A key that points to a
  row of another tenant is rejected as if the row did not exist. Generated
  migrations for scoped tables make unique indexes and foreign keys include the
  tenant column, since a global unique index would let a client tell "taken by
  another tenant" from "free".
- A pagination cursor is an input value like any other: it is validated by a
  schema and added to the query with `AND`, never trusted to carry a condition.
- An insert or an update that names the tenant or owner column with a value
  different from the scope's raises `Fuchikoma::Scope::Mismatch`. This holds
  even if the value came from the client, and RFC 002 already rejects unknown
  keys in input.
- A row that belongs to another tenant is reported exactly like a row that does
  not exist: `nil` or an empty result, never a "forbidden" answer.

#### The unscoped escape hatch

Some code legitimately works across tenants: a billing run, a migration, an
admin tool. It asks for that in writing:

```ruby
Fuchikoma::Scope.unscoped(reason: "monthly invoice export", scope: scope) do |access|
  access.repository(Books).count
end
```

| Rule | Detail |
|------|--------|
| Reason | A non-empty String of at most 200 characters. The static check requires a String literal. |
| Scope | `scope:` is a required keyword. It takes the current scope, so the event can name the request and the user, or an explicit `nil` in a boot task or a script. |
| Mode | `mode: :read` is the default. Every statement that changes data, including an insert, an update and a delete, needs `mode: :write`. A `count`, an `exists?` or a `sum` is a read. |
| Block | There is no non-block form. The handle `access` and every repository obtained from it are valid inside the block and raise `Fuchikoma::Scope::Misuse` afterwards, even if a lazy query is evaluated later. |
| Fiber | The handle belongs to the fiber that opened the block. Using it from another fiber, a spawned task or an offloaded block raises `Misuse`. |
| Record | The block emits an event when it opens and one when it closes, also when it ends with an error. |

The event `fuchikoma.scope.unscoped` carries the reason, the mode, the file and
line of the caller, and, when a scope was given, the request id, the user id and
the organisation id. The closing event adds the duration and, where the adapter
reports them, the number of statements for each repository and operation. It is
logged at the `warn` level, so it shows up in a default configuration.

Two limits follow from tying the handle to a fiber. External enumeration, such as
`Enumerator#next`, runs its block in another fiber, so a block that uses the
handle fails there; `each`, `lazy` and `first` work. And a cross-tenant job that
fans out work to `Runtime.spawn` or `Runtime.offload` opens a new `unscoped`
block inside each task, with its own reason and its own events, instead of
sharing one handle.

Changing the organisation of a scope is also a privileged act, for a job that
loops over tenants or a support tool:

```ruby
org_scope = scope.with_organisation(
  org.id,
  permissions: %w[reports.read],
  reason: "nightly usage report"
)
```

It needs a reason and the permissions that apply in the new organisation, because
the old ones do not. It emits `fuchikoma.scope.switched`. The result is an
ordinary scope bound to that organisation, and every condition still applies.
Changing the user, for example to let support staff act as a customer, is not
possible in this RFC; see the open questions.

#### Crossing a boundary

```ruby
payload = scope.to_h
# => { v: 1, user_id: 42, organisation_id: 7, request_id: "req_...",
#      permissions: ["books.read", "books.write"] }

Fuchikoma::Scope.load(payload) # => an equal scope
```

`to_h` produces only JSON types, with the permissions sorted. `Scope.load`
accepts only version 1 and only these keys, and raises `ArgumentError` for
anything else, including a payload that has both `"user_id"` and `:user_id`. It
exists for storage the application controls, such as the job table (v0.4) and
the interchange with the Rails gem (RFC 005). It is not a way to read a scope
from a request. The payload is trusted: anyone who can write the job table can
enqueue work as any user, so that table is protected like the database
credentials. Signing the payload is an open question.

#### Checks

The rules of `fuchikoma check` read the application's source with Prism, which
ships with Ruby 3.4, so the check needs no parser of its own. The rules land in
v0.2.3 and the `fuchikoma check` command that runs them in v0.2.4.

| Rule | Reports |
|------|---------|
| `scope/raw-access` | Use of the adapter's raw connection or dataset outside migrations, including inside a repository class. |
| `scope/reason` | A call to `Scope.unscoped`, `with_organisation` or `global!` whose `reason:` is missing or is not a String literal. |
| `scope/construction` | `Scope.new` or `Scope.load` outside the configured files: the resolver, jobs and `test/`. |
| `scope/retained-repository` | A repository created from a scope and kept in a constant, a class variable or a global. |

The prototype ran the `reason` and `construction` rules over nine lines, on Ruby
3.4.1 and 4.0.1. It flagged the five lines that broke a rule, left alone the four
correct ones, and ignored `Book.unscoped`, which is not a call on `Scope`. It
matched `Scope` and `Fuchikoma::Scope`, with or without a leading `::`. The other
two rules are designed, not prototyped. All of them are heuristics: they find the
common mistakes, not every one.

#### Signatures

```rbs
module Fuchikoma
  class Scope
    type id = Integer | String

    class Error < StandardError
    end
    class Missing < Error
    end
    class Incomplete < Error
    end
    class Mismatch < Error
    end
    class Misuse < Error
    end

    attr_reader user_id: id?
    attr_reader organisation_id: id?
    attr_reader request_id: String
    attr_reader permissions: Set[String]

    def self.new: (?user_id: id?, ?organisation_id: id?, request_id: String,
                   ?permissions: Enumerable[String | Symbol]) -> Scope
    def self.load: (Hash[String | Symbol, untyped] payload) -> Scope
    def self.unscoped: [T] (reason: String, scope: Scope?, ?mode: :read | :write)
                       { (Access access) -> T } -> T

    def with_organisation: (id organisation_id,
                            permissions: Enumerable[String | Symbol],
                            reason: String) -> Scope
    def permit?: (String | Symbol permission) -> bool
    def to_h: () -> Hash[Symbol, untyped]

    class Access
      def repository: [R < Repository] (Class[R] klass) -> R
    end
  end

  class Repository
    def self.scope_by: (?tenant: Symbol?, ?owner: Symbol?) -> void
    def self.global!: (reason: String) -> void
    def initialize: (Scope scope) -> void
  end
end
```

### Behaviour and errors

| Situation | Result |
|-----------|--------|
| A request with no credentials | The resolver returns `nil`, and the request gets an anonymous scope. |
| The resolver raises, or returns something that is not a scope or `nil` | `500`, logged, and no application code runs. |
| `Books.new(nil)`, for a scoped or a `global!` repository | Raises `Scope::Missing`. |
| The repository has a tenant column, the scope has no organisation | Raises `Scope::Incomplete`. The same for an owner column and a scope without a user. |
| A write names a tenant or owner column with a value other than the scope's | Raises `Scope::Mismatch`. |
| A repository class declares neither `scope_by` nor `global!` | Reported by the boot check, and raises on the first `new`. |
| `scope_by` without a column, or with only `nil` | Raises `ArgumentError`. |
| `global!` without a reason | Raises `ArgumentError`. |
| `unscoped` without a reason, with one over 200 characters, or without `scope:` | Raises `ArgumentError`. |
| An `unscoped` handle or its repository is used after the block, or in another fiber, task or thread | Raises `Scope::Misuse`. |
| A write through an `unscoped` handle opened in `:read` mode | Raises `Scope::Misuse`. |
| An upsert without the tenant column in its conflict target | Raises `Scope::Mismatch`. |
| `Scope.load` gets an unknown version, an unknown key or a duplicated key | Raises `ArgumentError`. |
| `Scope.new` gets an invalid identifier, request id or permission | Raises `ArgumentError`. |

The error classes decide the HTTP answer, using the centralised problem-details
handling of v0.1.6:

| Error | Answer | Why |
|-------|--------|-----|
| `Incomplete` | `403` | The request has no right to this data, for example an anonymous one. A later release may answer `401` with a challenge, once authentication exists. |
| `Mismatch` | `403` | The request tried to write data of another organisation or owner. The response does not say which value was wrong. |
| `Missing`, `Misuse` | `500` | The application is wrong. The error is logged with its class. |

The messages of these errors name the repository and the column, never a value.
Once authorization exists (v0.4.4), its deny-by-default answers `403` before the
repository is reached, and `Incomplete` becomes a second line of defence.

**Immutability.** A scope and its permission set are frozen. A copy with a
change is always a new scope, validated again.

**Permissions are names.** `permit?` tells whether a name is in the set and does
nothing else. Policies (v0.4.4) decide what a permission allows.

**Scope for long-lived connections.** A WebSocket gets its scope when it
connects (v0.3.4). Its permissions are a snapshot of that moment. RFC 003 does
not decide when a channel must check them again.

## Impact

### Concurrency

A scope is immutable, so every fiber and every thread can share one without a
lock. Creating and validating a scope took about 3 microseconds in the
prototype, with no system call and no yield. The resolver is the only part that
may wait, and it waits like any other code of the request.

RFC 001 says that `Fiber[]` storage carries observability data only, and that
RFC 003 defines how the scope is passed. This is the definition: as an argument,
never as implicit state. That choice has three consequences:

- A task created with `spawn` or a block sent to `offload` sees the scope only if
  its code closes over it. There is nothing left behind in a pool thread to leak
  into the next request.
- The only scope-related value the runtime puts in `Fiber[]` is the request id,
  as RFC 001 says. Events that the framework emits from code that holds a scope,
  such as the repository, `unscoped` and the jobs, take the user and the
  organisation from that scope. Application log lines do not carry them
  automatically. This keeps one source of truth, which also stays right after
  `with_organisation`. A test checks that no `Fiber[]` key and no thread variable
  holds a `Scope`.
- The `unscoped` handle is tied to the fiber that opened it, which the prototype
  confirmed: use from another fiber and from another thread both raised. A
  task created inside the block therefore cannot inherit the right to read
  everything.

### Security and scopes

The threats this design addresses, and how:

| Threat | Defence |
|--------|---------|
| A forgotten tenant filter | The repository adds it, and there is no query path without a scope. |
| A client-supplied id of another tenant's row | The lookup runs inside the scope, so the row is not found. |
| A client sets `organisation_id` in a body | RFC 002 rejects unknown keys, and `Mismatch` catches the rest. |
| A scope forged from a header or a cookie | `Scope.new` and `load` are for the resolver, jobs and tests, and the check flags them elsewhere. |
| Using the escape hatch without anyone noticing | A reason, an event at the `warn` level, read-only by default, and a handle tied to a block and a fiber. |
| Raw SQL that skips the conditions | The check flags raw access everywhere but in migrations, repositories included, and RFC 004 must make raw access visible. |
| A foreign key, an upsert or a unique index that crosses tenants | The checks and migrations described under "Repositories". |
| A repository or a cache kept across requests | Per-request creation, the `scope/retained-repository` rule, and cache keys that include the organisation. |
| A forged scope inside a job | The job table is trusted storage, and its protection is the application's. |
| Information leak by comparing "forbidden" and "not found" | Another tenant's row looks like a missing one. |

Limits, stated plainly:

- This is protection against mistakes, not a sandbox. Ruby code in the same
  process can call the database driver directly, use `send` or `ObjectSpace`, or
  build a scope with `Scope.new`. The static rules and the logs make that
  visible, but they do not make it impossible. Undefining `allocate` and
  refusing `Marshal` closes only the accidental routes.
- The conditions use the tenant and owner columns. An application whose isolation
  is a schema or a database per tenant needs an adapter feature that does not
  exist yet.
- A job runs with the scope it was enqueued with. Its permissions may be older
  than the user's current ones, so a sensitive job checks again.
- The reason of an `unscoped` call is free text and goes to the logs, so it must
  not contain secrets or personal data.

### Dependencies

No new runtime dependency. The core uses `json`, `set` and `securerandom`, which
ship with Ruby. The static check uses Prism, a default gem of Ruby 3.4 and later
(version 1.2.0 on Ruby 3.4.1), which is allowed by the rule that prefers the
standard library and default gems. It is not declared in the gemspec. An
acceptance criterion checks that the command runs under Bundler on Ruby 3.4 and
4.0 without it; if it does not, Prism is declared and `DEPENDENCIES.md` gets an
entry in the commit that does it.

### Compatibility

- Supported Ruby: 3.4 and later, where `Data.define` and `Data#with` exist.
- In v0.1.5 actions are written without a scope. The `scope:` keyword is added
  in v0.2.3. This is a breaking change before 1.0 and is announced in the
  changelog.
- The format of `to_h` carries a version, `v: 1`, so a job written by one release
  can be read by the next. A new version keeps a reader for the old one for at
  least one minor release.
- The error classes, the event names and the `fuchikoma check` rule names are
  public API from the release that ships them.
- Effect on the roadmap. The v0.2.3 commits cover the scope, its creation by the
  router, explicit passing, scope-aware repositories, `unscoped(reason:)` and one
  check rule. This RFC adds to them the boot check, `with_organisation`, the
  `mode:` of `unscoped`, `to_h` and `load` (needed by v0.2.5 and by the job
  releases), and three more rules. The `fuchikoma check` command stays in
  v0.2.4, so criterion 12 is met there. The roadmap should be updated with these
  items when the RFC is accepted.

## Acceptance criteria

The criteria are met over several releases: 1 to 11 and 13 to 19 in v0.2.3, 12
in v0.2.4 (where the command lands), 14 in the job releases of v0.4, and 5 and 8
run again on the ActiveRecord adapter in v0.8.0.

1. `Scope.new` accepts the identifiers, request ids and permissions defined
   above and rejects every other value, including an id of the other type, `0`,
   `2^63`, a string that starts with `-`, and a permission with a space. A scope,
   its permission set and its `to_h` result are frozen or JSON-only,
   `instance_variable_set` raises, `Scope.allocate` is undefined, and
   `Marshal.dump` raises.
2. The router creates exactly one scope for each request, before any application
   code. A resolver that returns `nil` gives an anonymous scope. One that raises,
   returns another type or returns a scope with a different request id gives a
   `500` without running the action. A request id from a header is used only when
   it is valid and the proxy is trusted.
3. No scope is stored implicitly. During a request, in a task created by `spawn`
   and in an `offload` block, `Fiber.current.storage`, `Thread.current.keys` and
   `Thread.current.thread_variables` hold no `Scope`, and `Fuchikoma::Scope` has
   no `current` method. The isolation test of criterion 5 also passes with
   `Fiber.current.storage` cleared before each call.
4. The boot check lists every repository class that declares neither `scope_by`
   nor `global!`, and the first `new` on such a class raises. `scope_by` with no
   column and `global!` with no reason raise `ArgumentError`, and a subclass
   inherits its parent's declaration.
5. An isolation test creates three organisations and two users per organisation,
   runs a random sequence of creates, reads, updates, deletes, counts and
   aggregates, and compares each result with an in-memory model. No row of
   another organisation is ever seen, changed or counted, and the owner
   condition holds for repositories that declare one. The seed is logged and can
   be replayed. It runs on SQLite and PostgreSQL.
6. A create or update that names the tenant or owner column with another value
   raises `Mismatch`, and a create without the column gets the scope's value.
   A bulk insert sets the columns on every row, and an upsert without the tenant
   column in its conflict target raises.
7. `Books.new(nil)` raises `Missing`, for a scoped and a `global!` repository.
   A repository with a tenant column given an anonymous scope raises
   `Incomplete`, and the HTTP answer for each error is the one in the table.
8. A query built with the structured API, including a structured `or`, a join, an
   outer join, a subquery, a union and an `INSERT ... SELECT`, cannot return or
   change a row of another organisation. The test also covers a pagination
   cursor that names another organisation's row.
9. A table reached through an association or an eager load applies its own
   repository's conditions with the same scope. A foreign key to a row of another
   organisation is rejected, and the generated migration for a scoped table
   includes the tenant column in its unique indexes and foreign keys.
10. `unscoped` requires a reason and an explicit `scope:`. It is read-only by
    default and refuses any write unless `mode: :write` is given. A handle and the
    repositories obtained from it fail after the block, in another fiber, in a
    spawned task, in an offloaded block and in another thread, also for a lazy
    query evaluated after the block. The opening and closing events carry the
    fields listed above at the `warn` level, and the closing event is emitted
    when the block raises.
11. `with_organisation` requires a reason and the permissions of the new
    organisation, emits `fuchikoma.scope.switched`, and returns a validated scope
    bound to the new organisation. No other way to derive a scope exists.
12. On a sample application that has exactly one violation of each rule, and
    whose allow-list is part of the sample, `fuchikoma check` reports each
    violation with its file and line, and nothing else. On the corrected
    application it reports none. The command runs under Bundler on Ruby 3.4 and
    4.0 without Prism in the gemspec. The `scope/raw-access` violation is inside
    a repository class.
13. `Scope.load(scope.to_h)` returns an equal scope. A payload with another
    version, an additional key or a duplicated key raises.
14. A job enqueued during a request runs with an equal scope, so the same user,
    organisation, permissions and request id, and the stored payload is exactly
    `to_h`, with no other key.
15. Error messages and the events of the scope errors contain repository and
    column names, and no submitted value.
16. Creating a scope is measured in the benchmark harness and its result is
    reported with the release, with the figure of the prototype (about 3
    microseconds) as the reference. It is not a gate in CI.
17. A repository kept in a constant, and a cache without the organisation in its
    key, are caught by the `scope/retained-repository` rule or by a test in the
    sample application.
18. A generated resource (v0.2.2) gets a repository with `scope_by`, and in the
    generated application a query that omits the scope fails in a runtime test
    and is reported by the check, as the roadmap's "done when" for v0.2.3
    requires.
19. After the implementation `DEPENDENCIES.md` lists no new runtime dependency,
    or, if criterion 12 fails without it, an entry for Prism.

## Drawbacks

- Passing the scope everywhere is more typing than a global "current tenant". It
  is the price of not leaking state between fibers, pool threads and jobs.
- The model fits applications that separate tenants by a column. Schema-per-
  tenant and database-per-tenant applications get less from it for now.
- The protection ends where Ruby's dynamism begins. A developer who really wants
  to read around the scope can, and the rules only make it visible.
- The static rules are heuristics. They miss code built dynamically and may flag
  code that is fine, so they need an allow-list.
- A scope that holds only identifiers means one more query to load the user, and
  a risk that the scope grows into a bag of everything. New parts need an RFC.
- Read-only by default makes the escape hatch slightly more irritating, which is
  intended but real.
- Treating a scope error as a `500` hides a missing sign-in behind a server error
  until authorization policies exist.
- A job's permissions are a snapshot and can be out of date.

## Alternatives considered

- **A "current scope" in thread or fiber storage.** Libraries that keep the
  current tenant in thread-local state, and Rails' `CurrentAttributes`, which is
  per thread or per fiber, are convenient. In Fuchikoma, the loop runs many
  requests in one thread, tasks are created and finish in fibers, and blocking
  work runs on a thread pool. Implicit state can be inherited by a child task, be
  missing in a pool thread, or survive into the next request. RFC 001 already
  keeps the scope out of `Fiber[]` for this reason.
- **ActiveRecord-style `default_scope`.** It is global to the model, easy to
  remove with `unscope` or `unscoped`, and does not know about the request. It
  also hides the condition from the reader. The ActiveRecord adapter of v0.8.0
  does not use it: the conditions come from the scope-bound repository, which
  applies them to the relations it returns.
- **Opt-in filtering**, such as policy scopes applied by hand. It still depends
  on remembering, which is the problem.
- **PostgreSQL row-level security.** It is stronger, because the database itself
  refuses the row. It needs the tenant set on the connection for each request,
  which interacts with the pool of RFC 004, and it works on one database only.
  It can be added later as a second layer, and is an open question.
- **Schema or database per tenant.** It isolates well but changes migrations,
  pools and backups. It belongs to an adapter feature, not to this RFC.
- **A naming convention for the escape hatch**, such as `unsafe_` methods. It is
  greppable but carries no reason and no event.
- **A scope that holds records**, such as the `User` and `Organisation` objects.
  It cannot be put in a job or shared with Rails, and it can be stale.

## Open questions

- Should the field be spelled `organisation_id`, as the requirements do, or
  `organization_id`, as most Ruby code does?
- Should an application be able to add its own parts to a scope, such as a
  `workspace_id`, and how would repositories declare more than one tenant
  dimension?
- Should a scope record an `actor_id`, so that a support person acting as a user
  is distinguishable from that user?
- Should the owner condition be optional per query, for records shared between
  users of one organisation?
- Should an anonymous request that reaches a scoped repository answer `401` with
  a challenge, rather than `403`, once authentication exists?
- Should application log lines carry the user and the organisation
  automatically, which needs a decision about implicit context?
- Should the job payload be signed, so that write access to the job table is not
  enough to act as any user?
- Should a job re-resolve its permissions when it runs, instead of keeping the
  snapshot?
- Should `unscoped` allow writes only when the application opts in, for example
  by configuration in production?
- Should long-lived connections check permissions again on a timer or on each
  message?
- Is a request id from `X-Request-Id` worth accepting at all?
- Should the check ship as a separate development gem, so that Prism never
  counts as a runtime dependency?
- Should PostgreSQL row-level security be offered as an adapter option?
- Is 200 characters the right limit for a reason?

## Unresolved objections

None yet.

## Decision

| Field | Value |
|-------|-------|
| Outcome | Accepted (founding period) |
| Date | 2026-12-04 |
| Decided by | Kevin Saison (founding maintainer) |
| Votes | 1 for, 0 against |

**Reasons:** It settles how data access is scoped before the data layer is
written. It was accepted before the earliest decision date above: the 14-day
comment period did not run. Nobody else commented. The decider is also the
author, and declares no employer interest.
