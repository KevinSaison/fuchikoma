# RFC 004: Persistence adapter contract

| Field | Value |
|-------|-------|
| Status | Accepted (founding period) |
| Author | Kevin Saison (KevinSaison) |
| Pull request | None (single maintainer, see RFC 000) |
| Roadmap release | v0.0.3 |
| Comment period opened | 2026-12-03 |
| Earliest decision date | 2026-12-17 (opening date plus 14 days) |

## Summary

Fuchikoma talks to a database through one small contract, so that the same
application runs on Sequel first and on ActiveRecord later, on PostgreSQL and
on SQLite. The contract has two halves. The core owns everything that must be
the same everywhere: a fiber-safe connection pool, transactions with an
after-commit hook, a structured query tree, the scope rewrite that RFC 003
requires, errors, events and the contract test suite. An adapter owns only what
depends on the driver: connecting, running a statement, transaction commands,
reading a table definition and translating errors. The adapter declares whether
its driver yields to the fiber scheduler, releases Ruby's global VM lock or
holds it, and the core places each statement accordingly. Raw SQL exists only
through the explicit `unscoped` handle of RFC 003.

## Motivation

The requirements ask for one persistence interface with adapters for Sequel and
ActiveRecord, migrations, seeds and connection pools sized for fibers (F6), and
fiber-safe connection handling with a transaction-aware after-commit hook (F7).
The acceptance tests are strict: the same sample application passes its suite
on both adapters, on PostgreSQL and SQLite, and a test with 1,000 fibers shows
no leaked connection and no deadlock.

Several decisions here are expensive to change, and the first measurements for
this RFC show why they cannot be left to each driver:

| Driver or library | What happens while it waits | How we know |
|-------------------|-----------------------------|-------------|
| `pg` 1.7.1 | Routes its waiting through `Fiber.scheduler`, since version 1.3.0, with exceptions: large objects, GSSAPI or LDAP authentication, and a connection that names only a `service`. | The README of `pg`. |
| `sqlite3` 2.10.2 | Keeps Ruby's global VM lock for the whole statement. A query of about 350 ms stopped a 5 ms heartbeat thread for about as long, in the main thread and in another thread. | Measured here with SQLite 3.45.1. |
| `extralite` 3.1.4 | Releases the lock periodically while SQLite works (when it prepares a query and every 1,000 rows, by default). The same query left the heartbeat gap at 5 to 6 ms, in a thread and in the main thread. | Its README, and measured here with the same query. |
| Sequel 5.111.0 | Its own connection pool keys connections by `Thread.current`, so all the fibers of one thread would share one connection. The `fiber_concurrency` extension keys them by `Fiber.current`. Fuchikoma's adapter does not use that pool. | Sequel's source. |

Three consequences follow. A pool made for threads is wrong for a loop that runs
every request in a fiber of one thread. `Runtime.offload` (RFC 001) does not
protect the loop from a driver that holds the lock, as RFC 001 already says, so
the choice of SQLite driver decides whether one slow query stops the process.
And a statement that is cancelled while a thread is running it leaves a
connection in an unknown state.

RFC 003 also depends on this one. It asks that the tenant and owner conditions
reach every table reference of a query (joins, subqueries, unions, inserts from
a select), that upserts name the tenant in their conflict target, that raw SQL
be visible, and that statements be counted for each repository. None of that is
reliable if each adapter builds its own SQL from loose fragments.

### Non-goals

- Model features such as callbacks, validations inside the repository, dirty
  tracking or soft deletes. Validation belongs to schemas (RFC 002).
- The job queue (v0.4). This RFC provides its transaction hook and nothing more.
- Read replicas, sharding and external caches (after 1.0).
- A MySQL adapter. The requirements list MySQL 8 and later, but the roadmap
  schedules PostgreSQL and SQLite first, and the contract does not prevent it.
- Search and vector features (v0.6).
- How a Rails application shares its database in sidecar mode: RFC 005. This RFC
  only provides the read-only mode it needs.

## Proposal

### Public interface

#### Naming

The core module is `Fuchikoma::Persistence`, and the commit scope stays `data`.
A module named `Fuchikoma::Data` would be found before Ruby's own `::Data` by
any code written inside `module Fuchikoma`, such as `Data.define` in RFC 002, and
fail with "undefined method 'define' for module Fuchikoma::Data". A test run for
this RFC reproduced exactly that.

The roadmap spells the adapter `Saitama::Data::Adapter`; here it is
`Fuchikoma::Persistence::Adapter`.

#### Layers

```
Repository -> Relation -> query tree -> scope rewrite -> core (pool, transaction,
events) -> Adapter -> driver
```

The scope rewrite runs for every statement of a repository, and it and everything
to its right are the same for every adapter. An adapter never sees a scope. It receives a query tree that already
carries the conditions, and some metadata for its events.

#### Repositories and relations

RFC 003 requires a repository to declare how it uses the scope. Here is the rest
of the interface:

```ruby
class Books < Fuchikoma::Repository
  table :books
  scope_by tenant: :organisation_id
  belongs_to :author, Authors
end

books = Books.new(scope)

books.find(7)                                   # => Books::Record or nil
books.where(status: "published").order(:title).limit(20).all
books.where { year >= 2000 }.count
books.where(id: [1, 2, 3]).preload(:author).all
books.create(title: "Dune", year: 1965)         # => Books::Record
books.update(7, title: "Dune Messiah")          # => Books::Record or nil
books.delete(7)                                 # => true or false
books.transaction { books.update(7, year: 1969) }
```

- A relation is immutable. Each method returns a new relation, and nothing runs
  until `all`, `first`, `count`, `exists?`, `each_batch` or another method that
  needs the result.
- `where` takes a hash, where a scalar means equality, `nil` means `IS NULL`, an
  array means `IN`, and a range means a comparison. With a block it takes an
  expression built from the table's columns and the operators `==`, `!=`, `<`,
  `<=`, `>`, `>=`, `in?`, `like`, `null?`, joined with `&`, `|` and `!`. There is
  no other way to write a condition, and no SQL string.
- Column names are checked against the table definition read at boot. An unknown
  column raises `ArgumentError`. A name is never put in a statement before that
  check, and table and column names must match `\A[a-z_][a-z0-9_]*\z`.
- Values are always bound parameters, never part of the statement text.
- `Books::Record` is a frozen `Data` class generated from the table definition.
  The values have the Ruby types of the type table below.
- `preload(:author)` loads the association with a second query through the
  target repository, bound to the same scope, as RFC 003 requires. `join` is
  explicit and is for filtering, not for loading.
- `all` returns at most `persistence.max_rows` records (10,000 by default) and
  raises `ResultTooLarge` beyond that. `each_batch(size:)` reads any number of
  rows in batches ordered by primary key.
- `update` and `delete` find the row with the primary key inside the scope. A row
  of another tenant gives `nil` or `false`, exactly like a missing row.
- A repository declared `readonly!` refuses every statement that changes data,
  before it reaches the adapter. RFC 005 uses it for tables that Rails owns.

#### The query tree

A repository builds a tree of immutable nodes, and the core hands it to the
adapter. These are the nodes:

| Node | Meaning |
|------|---------|
| `Select`, `Count` | Columns or a count from a table, with joins, conditions, order (column and direction), limit, offset, and an optional `union_all` branch. |
| `Insert`, `InsertSelect`, `Upsert` | Rows to add, rows copied from a select, or rows added with a conflict target and the columns to update. |
| `Update`, `Delete` | Changes or removals with conditions. |
| `Eq`, `Cmp`, `In`, `InSelect`, `IsNull`, `And`, `Or`, `Not` | Conditions. `Cmp` takes an operator from a closed list: `=`, `!=`, `<`, `<=`, `>`, `>=`, `LIKE`. An empty `In` is false. |
| `Table`, `Col`, `Join`, `Value` | References with an alias, a join of kind `:inner` or `:left`, and a bound literal for a select list. |

Insert, update, delete and upsert accept a `returning` list of columns. The tree
has no raw fragment, no common table expression and no window function, and it
has no right or full join, because their rows cannot be limited by a condition
in `ON`. An adapter turns the tree into a statement in its own dialect, with
bound parameters, and nothing else.

Every node checks itself when it is built. A table, alias or column name must
match `\A[a-z_][a-z0-9_]*\z`, an alias is unique in its statement, an operator
or a join kind outside the lists raises `ArgumentError`, and a union branch may
not carry its own order or limit. Statements that are not in the tree are
generated by the core from typed values only: savepoint names come from a
counter (`fuchikoma_sp_1`), timeouts are integers, isolation levels come from
a list, and migration operations are nodes of the same kind.

**The scope rewrite** is a function of the tree and the scope. It runs in the
core, before the adapter, for every statement whose origin is `:repository`:

- every `Table` reference of a scoped table gets its tenant and owner
  conditions: the main table in `WHERE`, a joined table in its `ON` clause (so a
  left join stays a left join), a subquery in its own `WHERE`, and each branch of
  a union;
- `Insert`, `InsertSelect` and `Upsert` set the tenant and owner columns from the
  scope (for `InsertSelect`, as `Value` nodes added to the target columns and to
  the select list), and raise `Scope::Mismatch` if the caller names them with
  another value or another spelling of the key;
- `Update` raises `Scope::Mismatch` if it sets a tenant or owner column;
- `Upsert` raises `Scope::Mismatch` unless its conflict target contains the
  tenant column and, for an owner-scoped table, the owner column. The adapter also
  adds the same conditions to the `DO UPDATE` branch, as a second line of defence;
- a scope without the organisation or the user that a table needs raises
  `Scope::Incomplete`, as RFC 003 says;
- a table with no declaration raises `Persistence::Undeclared`, and a write to a
  `readonly!` table raises `Persistence::ReadOnly`; both answer `500`;
- the rewrite fails closed: a node or condition without a rewrite rule raises
  `Persistence::Undeclared`, so a node added later cannot pass unchanged. The
  contract suite has a test for every `Node` class, found by reflection.

Statements whose origin is `:unscoped` are not rewritten. The core enforces the
`mode` of the handle on them instead: a write in `:read` mode raises
`Scope::Misuse`. Statements of origin `:migration` are exempt too, and only the
migrator can create them.

Declarations belong to tables. All repositories of one table must declare the
same `scope_by` (they may differ in `readonly!`), and the boot check raises on
a conflict. At boot the check also reads `unique_indexes` from the table
definition: a scoped table with a unique index that lacks the tenant column is
reported, and refused in production unless the repository declares it with
`allow_global_unique :index_name, reason: "..."`, because such an index lets a
client tell "taken by another tenant" from "free". This covers tables that
migrations of this framework did not create.

A prototype written for this RFC implemented the rewrite and ran it on SQLite
3.45.1 for three random seeds. In every run, with three organisations, it kept
the result of a select, a structured `or`, a left join (whose `ON` clause hid a
planted reference to another tenant's author), a subquery, a union and a count
inside the organisation of the scope; left another tenant's row untouched by an
update and a delete; raised `Mismatch` for an insert, an update and an upsert that broke a rule, and
refused an undeclared table; let two organisations
upsert the same slug without touching each other; and put no value in the
statement text. The independent review of the first version found holes that the
text above now closes, and the prototype was hardened and rerun for each:
right and full joins, an `InsertSelect` that did not set its target tenant, an
owner-scoped upsert that replaced a colleague's row, a rewrite that let unknown
nodes through, an operator or join kind that was pasted into the statement, a
scope with no organisation, and a `Symbol` key that dodged the `Mismatch` check.
All now raise before any statement runs.

#### The adapter

```rbs
module Fuchikoma
  module Persistence
    type blocking = :yields | :releases_gvl | :holds_gvl
    type isolation = :read_committed | :repeatable_read | :serializable

    class Capabilities
      attr_reader dialect: Symbol
      attr_reader blocking: blocking
      attr_reader transactional_ddl: bool
      attr_reader returning: bool
      attr_reader savepoints: bool
      attr_reader isolation_levels: Array[isolation]
      attr_reader max_writers: Integer?
    end

    class Statement
      attr_reader node: Query::Node
      attr_reader origin: :repository | :unscoped | :migration
      attr_reader repository: String?
      attr_reader timeout: Float?
    end

    class Result
      attr_reader rows: Array[Hash[Symbol, untyped]]
      attr_reader count: Integer
    end

    class Column
      attr_reader name: Symbol
      attr_reader type: Symbol # :string, :text, :integer, :float, :boolean, :time, :date, :uuid or :json
      attr_reader limit: Integer?
      attr_reader null: bool
      attr_reader default: untyped
      attr_reader primary_key: bool
    end

    class UniqueIndex
      attr_reader name: String
      attr_reader columns: Array[Symbol]
    end

    class ForeignKey
      attr_reader name: String
      attr_reader columns: Array[Symbol]
      attr_reader target: Symbol
    end

    class TableDefinition
      attr_reader name: Symbol
      attr_reader columns: Array[Column]
      attr_reader unique_indexes: Array[UniqueIndex]
      attr_reader foreign_keys: Array[ForeignKey]
    end

    class Adapter
      def capabilities: () -> Capabilities
      def connect: (Hash[Symbol, untyped] settings) -> untyped
      def close: (untyped connection) -> void
      def alive?: (untyped connection) -> bool
      def reset: (untyped connection) -> void
      def run: (untyped connection, Statement statement) -> Result
      def run_raw: (untyped connection, String sql, Array[untyped] binds) -> Result
      def begin_transaction: (untyped connection, ?isolation: isolation?) -> void
      def commit: (untyped connection) -> void # raises TransactionAborted if the database rolled back
      def rollback: (untyped connection) -> void
      def savepoint: (untyped connection, String name) -> void
      def release_savepoint: (untyped connection, String name) -> void
      def rollback_to_savepoint: (untyped connection, String name) -> void
      def cancel: (untyped connection) -> void
      def table_definition: (untyped connection, Symbol table) -> TableDefinition
      def create_database: (Hash[Symbol, untyped] settings) -> void
      def drop_database: (Hash[Symbol, untyped] settings) -> void
      def migration_lock: [T] (untyped connection) { () -> T } -> T
      def translate_error: (Exception error) -> Error
    end
  end
end
```

An adapter is small on purpose. It has no pool, no transaction logic, no scope
and no event code, so there is one place to get each of them right. It must:

- turn a `Statement` into one SQL statement with bound parameters, in its own
  dialect, using only the nodes above;
- return rows as hashes with symbol keys and Ruby values of the types below;
- implement `cancel` as a best effort to stop the statement in progress on that
  connection (for PostgreSQL a cancel request);
- implement `reset` to leave a connection clean after a transaction that ended
  badly or a changed session setting;
- translate every driver exception with `translate_error` by its SQLSTATE or
  error code, and build the message itself from the table and constraint names
  (found in the introspected definition), never from the driver's text, which can
  contain values (PostgreSQL repeats the conflicting key in `DETAIL`, and the
  value in "invalid input syntax for type uuid"). An error it does not know
  becomes a plain `Persistence::Error`;
- execute a migration operation (`run` with origin `:migration`), and create or
  drop a database for `fuchikoma db create` and `reset`.

The first adapters live in separate gems of the same repository,
`fuchikoma-sequel` and, later, `fuchikoma-activerecord`, so that the core gem
carries none of their dependencies. The Sequel adapter uses `Sequel::Database` as
a dialect and a connection factory, through its hooks `connect`,
`valid_connection?` and `disconnect_connection`, and never through its own pool.

#### Configuration

| Setting | Default | Meaning |
|---------|---------|---------|
| `persistence.pool_size` | 10 | Connections of one pool |
| `persistence.pool_timeout` | 5 s | How long a fiber waits for a connection |
| `persistence.pool_max_waiting` | 1,000 | Fibers allowed to wait; beyond it `PoolBusy` |
| `persistence.statement_timeout` | 15 s | Longest statement; `StatementTimeout` beyond it |
| `persistence.max_rows` | 10,000 | Rows `all` may return |
| `persistence.max_lifetime` | 30 min, with jitter | Age at which an idle connection is replaced |
| `persistence.allow_blocking_adapter` | `false` in production | Whether `:holds_gvl` is accepted |
| `persistence.idle_in_transaction_timeout` | 30 s | Longest a transaction may sit idle on PostgreSQL |
| `persistence.offload_threads` | `pool_size` | Threads of the pool used for statements of `:releases_gvl` adapters |

#### Raw SQL

There is no raw SQL in repositories. When a statement cannot be written with the
tree, the application asks for it on the `unscoped` handle of RFC 003:

```ruby
Fuchikoma::Scope.unscoped(reason: "refresh materialized view", scope: scope, mode: :write) do |access|
  access.raw("REFRESH MATERIALIZED VIEW stats", reason: "no tree node for it")
end
```

`access.raw(sql, *binds, reason:)` runs through the same pool, adds no scope
condition, needs an `unscoped` block, so its mode and reason apply. In `mode: :read` it
runs in a read-only transaction on PostgreSQL and with `PRAGMA query_only` on
SQLite. A raw statement is always sent with the extended protocol, even without
parameters, so one call cannot carry several statements. It emits `fuchikoma.persistence.raw` at the `warn` level. The
`scope/raw-access` rule of RFC 003 flags anything else that reaches a driver
object. Migrations use the adapter directly and are exempt from that rule.

#### Transactions

```ruby
Fuchikoma::Persistence.transaction do |tx|
  order = Orders.new(scope).create(total: 100)
  tx.after_commit { Mailer.deliver_later(order.id) }
  tx.after_rollback { logger.warn("order rolled back") }
end
```

- A transaction belongs to the fiber that opened it, and pins one connection for
  the whole block. Every repository call in that fiber inside the block uses it,
  without passing anything. A handle used from another fiber, task or thread
  raises `Misuse`.
- Outside a transaction, each statement takes a connection for its own duration
  and gives it back, so thousands of fibers can share a small pool.
- `Persistence.with_connection { }` pins a connection without a transaction, for
  a session setting or an advisory lock.
- A transaction inside a transaction joins the outer one. `savepoint: true` makes
  a savepoint instead, and rolls back to it when the block raises.
- `isolation:` accepts the levels the adapter lists in its capabilities.
- `after_commit` blocks run after the outermost commit, in the order they were
  registered and in the same fiber, after the connection went back to the pool
  unless `with_connection` still holds it. If one raises, the others still run,
  and the errors are raised together as `AfterCommitError`; the data is already
  committed, so a caller must not retry the write. On a rollback they are
  dropped and the `after_rollback` blocks run. Called outside a transaction,
  `after_commit` runs at once. A hook is lost if the process stops between the
  commit and the hook, so anything that must survive a restart, like a job
  (v0.4), is a row written inside the transaction, and the hook only wakes the
  worker.
- A block that raises `Fuchikoma::Cancelled` (RFC 001) rolls back, because
  `Cancelled` is an `Exception` and the transaction uses `ensure`, with the
  exceptions listed under cancellation below.
- `commit` raises `TransactionAborted` when the database rolled back instead,
  for example PostgreSQL answering a `COMMIT` of an aborted transaction with the
  tag `ROLLBACK`, which happens when a joined inner block raised and was rescued
  inside the outer one. The hooks are then dropped, not run.
- `transaction(retries: n)` runs the block again, up to `n` times, only for
  `SerializationFailure` and `Deadlock`, and only in an outermost transaction;
  in a joined or nested one it raises `ArgumentError`. Each attempt starts with
  its hooks empty. The default is 0. A block that has a side effect other than
  the database must not use it.
- A hook registered inside a savepoint that is rolled back is dropped.
- A transaction ends within `idle_in_transaction_timeout` on PostgreSQL, which
  the core sets when it opens the connection.
- `SQLite` write transactions begin with `BEGIN IMMEDIATE`, so a read followed
  by a write cannot fail half way with `SQLITE_BUSY`; the adapter declares
  `max_writers: 1` and the core serialises write transactions with a lock that
  yields the fiber before it takes a connection.
- A task started with `spawn`, or a nested fiber such as the one behind
  `Enumerator#next`, does not share the transaction: it uses another connection
  and runs outside it. `Misuse` cannot catch that for a plain `Fiber.new`.
  A parent that waits for a child inside a transaction holds one connection and
  needs another for the child, so a small pool can run dry until `PoolTimeout`.

#### Types

The adapter returns and accepts these Ruby types, which match RFC 002:

| Column | Ruby value |
|--------|-----------|
| text, varchar | `String` (UTF-8) |
| smallint, integer, bigint | `Integer` |
| real, double precision | `Float`, finite; NaN and infinity raise `DataError` |
| boolean | `true` or `false` |
| timestamp with time zone | `Time`, in UTC |
| timestamp without time zone | Refused, except in a column declared `column :created_at, as_utc: true` of a repository, for tables written by Rails |
| date | `Date` |
| uuid | `String`, lower case |
| json, jsonb | the parsed Ruby value: a `Hash` with string keys, an `Array`, or a scalar |

SQLite has no boolean, date or time column type, so its adapter stores booleans as
0 and 1, times as text in the fixed form `YYYY-MM-DDTHH:MM:SS.ffffffZ` (always
six digits and a `Z`, so that text sorts like time), and dates as `YYYY-MM-DD`,
and returns them as the Ruby types above. Exact decimals are an open question.

#### Introspection and derived schemas

The core reads the definition of each table at boot, with `table_definition`, and
checks it against the repository. From it, v0.2.2 derives the input and output
schemas of RFC 002:

| Column | Schema field |
|--------|--------------|
| `varchar(n)` | `string`, `max: n` |
| `text` | `string`, with the default limit of RFC 002 |
| `smallint`, `integer`, `bigint` | `integer`, with `min` and `max` of the column's size |
| `uuid` | `string`, `format: :uuid` |
| float types | `float` |
| `boolean` | `boolean` |
| `timestamptz`, `date` | `time`, `date` |
| `jsonb`, `json` | not derived; declared by hand |
| not null with no default | required in the input schema |
| not null with a default, or nullable | optional in the input schema, with `nullable: true` when nullable |
| primary key or generated column | absent from the input schema, present in the output |

The tenant and owner columns of a scoped table are left out of the input schema,
so that a client cannot even name them, and out of the output schema unless the
repository lists them in `expose:`. A value that the column cannot hold, such as
a number too large for a `smallint`, raises `DataError` (SQLSTATE class 22) if it
reaches the database.

#### Migrations

```ruby
# db/migrate/20261203101500_create_books.rb
class CreateBooks < Fuchikoma::Migration
  def change
    create_table :books, tenant: true do |t|
      t.string :title, limit: 200, null: false
      t.integer :year
      t.index [:slug], unique: true
    end
  end
end
```

- A migration is a class with `change`, or with `up` and `down` when it cannot be
  reversed. The file name starts with a UTC time stamp.
- `tenant: true` adds the tenant column as not null, and makes every unique index
  and foreign key of the table include it, as RFC 003 requires.
- The applied versions are in the table `fuchikoma_migrations`, with the name and
  the time of each. The migrator takes `migration_lock`, so that two processes
  deploying at once do not apply the same migration twice.
- When the adapter has `transactional_ddl`, each migration runs in a transaction.
  When it does not, the migrator says so before it starts.
- `execute` in a migration takes raw SQL and needs a `reason:`.
- `fuchikoma db migrate`, `rollback`, `seed`, `create` and `reset` (v0.2.1) are
  thin commands over this. `fuchikoma db schema dump` writes `db/schema.rb` in
  the same DSL from the table definitions, and `schema load` applies it. The
  seeds loader runs `db/seeds.rb` inside an `unscoped` block with its own reason.
- A migration operation is a node of the same kind as the query tree, so names
  are checked in the same way, and it reaches the adapter as a `Statement` with
  origin `:migration`, created only by the migrator.

#### Observability

Every statement emits `fuchikoma.persistence.statement` with the operation, the
tables, the repository, the origin, the duration, the number of rows and the
request id of the scope. The text of the statement has `?` where the values go, and
the values are not logged unless `persistence.log_binds` is on, which is refused
in production. The core counts the statements of each repository and operation,
and reports them to the closing event of RFC 003. The pool exposes the number
of connections in use, the number of fibers waiting, the time spent waiting and
the counts of timeouts, refusals and discarded connections.

#### Errors

| Error | Meaning | Default HTTP answer |
|-------|---------|---------------------|
| `PoolTimeout` | No connection within `pool_timeout`. | `503` with `Retry-After` |
| `PoolBusy` | `pool_max_waiting` fibers are already waiting. | `503` with `Retry-After` |
| `ConnectionError` | The database cannot be reached. | `503` |
| `StatementTimeout` | A statement exceeded `statement_timeout`. | `503` |
| `ConstraintViolation` | `kind` is `:unique`, `:foreign_key`, `:not_null` or `:check`, with the constraint name and columns. | `409` for `:unique`, otherwise `500` |
| `SerializationFailure`, `Deadlock` | The database asked for a retry. | `503` |
| `ResultTooLarge` | `all` found more than `max_rows` rows. | `500` |
| `LockTimeout` | A SQLite write lock was not available in time (`SQLITE_BUSY`). | `503` |
| `TransactionAborted` | `commit` found that the database had rolled back. | `500` |
| `DataError` | The database refused a value (range, NaN, bad encoding), SQLSTATE class 22. | `500` |
| `Undeclared`, `ReadOnly` | A table has no declaration, or a write reached a `readonly!` table. | `500` |
| `AfterCommitError` | One or more after-commit blocks raised. | none; raised to the caller |
| `Misuse` | A transaction or connection was used from another fiber. | `500` |

All are subclasses of `Fuchikoma::Persistence::Error`. A driver error that
`translate_error` does not know becomes a plain `Persistence::Error`. A message
names the table, the constraint and the columns, never a value, and is built from
the introspected definition and not from the driver's text. The statuses use the
problem-details handling of v0.1.6.

#### The contract test suite

`Fuchikoma::Persistence::ContractTest` is published with the core gem, as a
Minitest module and as RSpec shared examples. An adapter passes when it includes
the suite and every group is green on a real database. Each group is tagged with the release that introduces it: in v0.2.0, the
pool with 1,000 fibers, cancellation, the declared blocking class,
transactions and savepoints, after-commit, error translation without values, and
the types; in v0.2.1, migrations, their lock, and schema dump and load; in
v0.2.2, queries and their results, introspection, and the reflection test that
every tree node has a rewrite rule; in v0.2.3, the isolation test of RFC 003 on
every tree node, raw access and statement counts. The suite for a release is the
sum of the groups up to it. A database that is `:memory:` is not used by the pool
tests, because each connection would be a different database: they use a file.

### Behaviour and errors

**The pool.** It is made for fibers.

- A connection belongs to one fiber at a time. The pool keys its checked-out
  connections by `Fiber.current`, never by thread. A fiber that asks again while
  it holds one gets the same connection.
- Waiting for a connection yields the fiber. A fiber waits at most
  `pool_timeout`, and at most `pool_max_waiting` fibers may wait, so a burst
  cannot queue without limit. Beyond that the answer is `PoolBusy` at once.
- A connection is created only if the pool is below `pool_size`. The count is
  taken before the connection is opened, so concurrent fibers cannot open more
  than the limit, and it is given back, with a wake-up for a waiting fiber, if
  opening fails. Opening is I/O and yields.
- An idle connection is checked with `alive?` before use if it has been idle for
  more than a minute, and replaced when it is older than `max_lifetime`, with a
  random spread so they do not all expire together.
- A connection returned inside a transaction is rolled back and logged as a bug.
- A connection returned while a statement was still in progress is **discarded**,
  never reused. The core marks it, calls `cancel`, closes it, and gives its slot
  back at that moment, waking a waiting fiber, which opens a new connection. This
  happens when `Cancelled` or a timeout interrupts a fiber. A discarded connection
  is never rolled back by hand: closing it does that.
- All of the pool's bookkeeping runs on the loop thread. A statement that ran on
  an offload thread is awaited by a small task that closes the connection and
  frees the slot, so the number of open connections never exceeds `pool_size`,
  even while a cancelled statement is still finishing on its thread.

A prototype of these rules ran on the minimal scheduler of the RFC 001 probe,
with statements simulated by a 10 ms wait. With a pool of 10 connections and 1,000
fibers, all 1,000 completed in about 1,020 ms (the ideal is 1,000 ms), with 10
connections created, all idle at the end, none held, and 990 fibers waiting at the
peak. A fiber that used the pool twice got the same connection. With one
connection, a timeout of 0.1 s and at most 2 waiting, four more fibers ended as two
`PoolTimeout` and two `PoolBusy`. The review of the first version found two
flaws that the prototype now fixes and tests: a fiber waiting for a connection
that was discarded was served only when its own timeout expired (it is now served
at once, 101 ms after the cancel in the test), and a connection that failed to open
kept its slot (it no longer does).

**Where a statement runs.** The core reads `capabilities.blocking`:

| Value | Meaning | Where the core runs `run` |
|-------|---------|--------------------------|
| `:yields` | The driver waits through the scheduler, like `pg` 1.7.1. | On the loop, in the fiber. |
| `:releases_gvl` | The driver releases the lock while it works, like `extralite`. | With `Runtime.offload` (RFC 001). |
| `:holds_gvl` | The driver keeps the lock, like `sqlite3` 2.10.2. | In the fiber, because offloading would not help. Every statement stops the process for its duration. |

The contract suite measures the class: it runs a slow statement beside a
ticking fiber and fails an adapter whose declared class does not match what
happens. In production, an adapter declared `:holds_gvl` refuses to boot unless
`persistence.allow_blocking_adapter` is set, and the stall detector of RFC 001
reports each long statement. For SQLite the first adapter therefore uses
`extralite`, with the Sequel adapter that gem provides. Statements of
`:releases_gvl` adapters run on the pool of `persistence.offload_threads` threads,
which is separate from the general one of RFC 001, so database waits and other
offloaded work cannot starve each other and a transaction waiting for a thread
cannot be stuck behind statements that wait for its lock. A thread hand-off costs
time for a statement that takes microseconds, which the benchmarks of v0.0.4 must
measure (open question).

**Cancellation and offload.** RFC 001 says that cancelling a fiber stops the wait
but not the thread. For a statement run with `offload`, the order is fixed: the
fiber's `ensure` first marks the connection for discarding and calls `cancel`, and
never issues a `ROLLBACK`, because that would put two threads on one connection.
The connection is closed, and its slot freed, when the thread comes back, and the
result is thrown away. A second `Cancelled` during a rollback discards the
connection too. A `Cancelled` during `COMMIT` leaves the outcome unknown, so the
connection is discarded and both sets of hooks are dropped. `after_rollback` hooks
run only when the rollback is known to have happened.

**Statement timeout.** It is cooperative, as RFC 001 describes. On PostgreSQL the
core sets `statement_timeout` for the session when it opens the connection, and
with `SET LOCAL` inside a transaction, which stays correct behind a connection
pooler in transaction mode. It also bounds the wait of the fiber, one second
longer than the server's limit, so the server's answer normally arrives first. The
error code 57014 comes both from the server's timeout and from our own `cancel`;
the core knows whether it called `cancel`, and reports `StatementTimeout` only for
the first. `PG::Connection#cancel` returns an error string instead of raising, and
a string result discards the connection. Before libpq 17 that request is not
encrypted, which the adapter documents. For SQLite, `extralite` has
`Database#interrupt`, which `cancel` uses; the `:holds_gvl` driver cannot be
interrupted and has no enforceable statement timeout.

**Fibers that start fibers.** A task started with `spawn` does not inherit a
connection or a transaction. It checks out its own, so it is not part of its
parent's transaction. Code that needs one transaction across tasks must not
split it.

**Errors never carry data.** `translate_error` removes values from the message,
the core adds none, and the events carry the statement text with `?` only.

## Impact

### Concurrency

The pool, the transaction pinning and the placement of statements are all in the
core, written once for fibers, and tested with the same scheduler as RFC 001.
Waiting for a connection and waiting for the database both yield. The loop is
stopped only by a `:holds_gvl` driver, and the contract suite and the stall
detector make that visible. Pool memory is bounded by `pool_size` connections
and `pool_max_waiting` waiting fibers.

Jobs run as fibers in the same process (v0.4) and share this pool. A burst of jobs
can use all the connections and starve requests. A reserved share for requests is
an open question.

### Security and scopes

This RFC is where the guarantees of RFC 003 become real:

- The scope rewrite is applied to the tree in the core, so every adapter gets the
  same isolation, and the contract suite checks it on every node type.
- Values are always bound. Every node checks its names, operators and join kinds
  when it is built, and the few statements the core writes itself use typed
  values only. Together they leave no way to inject SQL through the structured
  API.
- Raw SQL needs `unscoped`, a reason and an event. The tree has no raw fragment,
  so a structured query cannot widen a condition with one.
- A scoped table gets unique indexes and foreign keys that include the tenant
  column, from the migration helper.
- Errors and events carry no values, so a unique violation cannot reveal the
  value that clashed.
- The tenant and owner columns are left out of derived input schemas.

Limits: the check of foreign keys to another scoped table, which RFC 003 asks for,
is in the repository and not in the database. A database foreign key that
includes the tenant column is the second line, and is generated by `tenant: true`.
The database is trusted to enforce its own constraints and permissions.

### Dependencies

The core gem gets no new runtime dependency: the tree, the pool, the transactions
and the contract suite are our own code on `monitor`, `thread` and `time`.

The adapter gems are separate, with their own lists, as `DEPENDENCIES.md`
allows. `fuchikoma-sequel` would depend on:

| Gem | Version inspected | Licence | Used for |
|-----|-------------------|---------|----------|
| `sequel` | 5.111.0 | MIT | Connections and dialects for PostgreSQL and SQLite. |
| `pg` | 1.7.1 | BSD-2-Clause | PostgreSQL driver, `:yields`. |
| `extralite` | 3.1.4 | MIT | SQLite driver, `:releases_gvl`. |

`extralite` is built against the system SQLite. The requirements ask for SQLite
3.45 or later, so a system with an older library uses `extralite-bundle`, which
carries its own.

`sqlite3` (2.10.2, BSD-3-Clause) is allowed for tests and development only,
because it is `:holds_gvl`. Each entry gets its record in `DEPENDENCIES.md`, with
alternatives and a removal plan, in the commit that adds it.

### Compatibility

- Supported Ruby: 3.4 and later. Supported databases: PostgreSQL 15 and later,
  SQLite 3.45 and later, as in the requirements.
- The pool, the tree, the errors, the event names and the contract suite are
  public API from the release that ships them. The adapter interface is public
  once the second adapter (v0.8.0) exists, and may change before then with a
  changelog note.
- The roadmap lists `Saitama::Data::Adapter`. This RFC calls the module
  `Fuchikoma::Persistence`, for the reason above.
- Effect on the roadmap. v0.2.0 gets the pool rules, the blocking classes, the
  error classes and the contract suite groups of its release. The query tree
  comes with the repository commits of v0.2.2, and the scope rewrite and
  `access.raw` with the scope commits of v0.2.3, where RFC 003 puts the scope. The
  schema dump and load and the seeds loader of v0.2.1 are described above.
  The roadmap should be updated with these items when the RFC is accepted.

## Acceptance criteria

The criteria are met over several releases: 1 to 4, 7 to 9 in v0.2.0; 11 and 12
in v0.2.1; 6, 10, 13 and 14 in v0.2.2; 5 and 15 in v0.2.3. The contract suite
runs again on ActiveRecord in v0.8.0.

1. The pool keys connections by fiber. With a pool of 10 and 1,000 fibers, each
   running a simulated 10 ms statement under the test scheduler, with a
   `pool_timeout` of 5 s, all finish, no connection leaks, none is held at the
   end, and ten were created. A fiber that asks again gets the same connection.
2. A fiber that waits longer than `pool_timeout` gets `PoolTimeout`, and one that
   arrives when `pool_max_waiting` are waiting gets `PoolBusy` at once. A test
   with a `pool_max_waiting` smaller than the number of fibers shows both.
3. A fiber cancelled or timed out during a statement, on a `:yields` adapter and on
   a `:releases_gvl` one, leaves no connection in the pool that was in the middle
   of a statement. The slot is freed when the connection is closed, a waiting
   fiber is served at once and not at its own timeout, the pool never holds more
   than `pool_size` open connections even while an offloaded statement finishes,
   and no `ROLLBACK` is sent on the discarded connection. A connection that fails
   to open, after yielding, does not keep its slot.
4. The contract suite classifies each adapter with a slow statement that the
   adapter supplies for its dialect, run beside a ticking fiber. An adapter that
   declares `:yields` must let the loop tick while the statement runs inline, one
   that declares `:releases_gvl` only while it runs offloaded, and one that
   declares `:holds_gvl` stops the ticks either way. The loop counts as stopped when
   a gap exceeds three times the tick, in at least two of three runs. An adapter
   declared `:holds_gvl` refuses to boot in production unless the setting allows it.
5. The isolation test of RFC 003 (criterion 5) runs through the real core on every
   node class, found by reflection: select, structured `or`, inner and left
   join, subquery, union, count, insert, insert from a select, update, delete and
   upsert, with and without an owner column. No row of another tenant is seen or
   changed, `Mismatch` is raised for the cases above, `Incomplete` for a scope
   without the organisation, and a node class without a rewrite rule fails the
   suite. It runs on PostgreSQL and SQLite, with a logged seed.
6. Every node constructor refuses a name that does not match the pattern, an
   operator or a join kind outside the lists, a duplicate alias and a union branch
   with its own order or limit, and an attempt to pass a value as text. A value that
   looks like SQL appears in no statement text and changes no statement. The
   savepoint names, the timeouts and the isolation levels sent by the core come from
   typed values.
7. Transactions: a block that raises rolls back, a nested block joins, a savepoint
   rolls back alone, the isolation levels of the capabilities work, and a handle
   used from another fiber, task or thread raises `Misuse`. A block cancelled with
   `Cancelled` rolls back. A joined block that raises and is rescued inside the
   outer one makes `commit` raise `TransactionAborted` and runs no hook.
   `retries:` repeats only for `SerializationFailure` and `Deadlock`, only in an
   outermost transaction, and each attempt starts with no hooks. On SQLite two
   fibers that write concurrently both succeed within the timeout without a
   `LockTimeout`, and the loop does not stall beyond the threshold of RFC 001.
8. `after_commit` runs after the outermost commit, after the connection went back
   to the pool unless `with_connection` holds it, in order, and not at all after a
   rollback or a rolled-back savepoint. A raising block does not stop the others
   and the error is raised as `AfterCommitError`. Outside a transaction it runs at
   once.
9. Errors: each driver error maps to the classes in the table by its code, a
   unique violation gives `ConstraintViolation` with the constraint name and its
   columns from the introspected definition, and the message and the events of
   every error contain no value, including for a bad UUID and for a unique
   violation. A statement that exceeds `statement_timeout` gives
   `StatementTimeout`, and one interrupted by our own `cancel` does not.
10. A repository `all` stops at `max_rows`, and `each_batch` reads more than that,
    in order, on a single-column primary key and refuses a composite one.
    `preload` makes one query for each association, with the scope, and an empty
    list of keys makes no query.
11. Migrations: apply, roll back, version table, lock (two processes migrating at
    once apply each migration once), `tenant: true` indexes and keys that include
    the tenant column, and `execute` without a reason is refused. A migration is
    transactional where `transactional_ddl` is true. Schema dump and load round
    trip a sample schema, and the seeds loader runs in an `unscoped` block.
12. `fuchikoma db create`, `migrate`, `rollback`, `seed` and `reset` work on a
    fresh application on both databases.
13. For a table, the derived input and output schemas follow the table above,
    including the limits of the integer types, leave out the tenant and owner
    columns unless exposed, and the values read have the Ruby types of the type
    table on both databases. The boot check reports a scoped table with a unique
    index that lacks the tenant column.
14. The CRUD example uses one schema class for the table, the form input and the
    JSON output, and a test checks that the three uses refer to the same object.
15. `access.raw` works only inside `unscoped`, refuses a write in `:read` mode on
    both databases, refuses several statements in one call, emits its event, and
    leaves no connection pinned; statement counts for each repository and
    operation reach the closing event of RFC 003.

## Drawbacks

- The core owns more than in most designs, so the adapters are thin but the core
  is a lot of code to write and to test.
- A query tree limits what can be written without raw SQL. Window functions,
  recursive queries and database-specific operators need `raw`, with its reason,
  until a node exists for them.
- The expression syntax is small. Users used to the full power of an ORM will
  find things missing at first.
- A `:holds_gvl` driver stops the process, and the answer is to refuse it in
  production. A team that only has `sqlite3` installed must change driver.
- One pool for requests and jobs can starve one of them.
- Discarding every interrupted connection costs a reconnection, which is slow
  on a busy database.
- Two adapter gems and a contract suite are more to maintain than one adapter.
- Generated records are `Data` objects, so they are immutable and cannot be
  patched with a callback.

## Alternatives considered

- **Use Sequel or ActiveRecord directly, with no contract.** Fastest to build. It
  would tie the scope rule to one library's query builder, and it would leave the
  pool keyed by thread in Sequel's case, unless every user remembers the
  `fiber_concurrency` extension.
- **Make each adapter implement its own pool and transactions.** Simpler core, but
  the fiber rules would be written twice, and the 1,000-fiber requirement of F7
  would be tested on each.
- **Rewrite scope conditions inside each adapter.** Closer to the dialect, but it
  repeats the part of RFC 003 that must never differ between adapters.
- **Raw SQL fragments in conditions, as many query builders allow.** Convenient.
  It gives up the guarantee that a structured query cannot widen its condition.
- **A thread-based pool with a fiber veneer.** Works with thread-bound drivers but
  keys connections by the wrong thing for a loop with one thread.
- **Offload every statement to a thread.** It protects the loop from a blocking
  driver only if the driver releases the lock, which `sqlite3` does not. It also
  costs a thread hand-off for each `pg` query that would have yielded for free.
- **`sqlite3` as the SQLite driver.** The most used, and the first one measured
  here to stop the process.
- **An existing fiber-aware pool such as the one in `async-pool`.** It would add a
  runtime dependency for a short piece of code that we have to test closely
  anyway, and the contract of the repository does not need its extra features.
- **Name the module `Fuchikoma::Data`**, as the roadmap does. It hides `::Data`.

## Open questions

- Should the adapters live in the same repository, as proposed, or in separate
  ones?
- Should exact decimals (`BigDecimal`) be a column type, and how do they map to
  the schema types of RFC 002?
- Should `json` and `jsonb` columns get a derived schema, or always be written by
  hand?
- Should requests have a reserved part of the pool that jobs cannot use?
- Does the thread hand-off of a `:releases_gvl` adapter cost more than it saves
  for statements that take microseconds, and should small ones run inline?
- Should a task spawned while its parent holds a transaction be refused when it
  uses the database, instead of silently running outside the transaction?
- Should a Rails table's `timestamp without time zone` column be read as UTC by
  default in a `readonly!` repository?
- Are 15 seconds for a statement, 10,000 rows for `all`, 10 connections and 1,000
  waiting fibers good defaults?
- Should the tree get nodes for window functions and recursive queries, or stay as
  small as it is?
- Does the pool need prepared statements, and how do they work behind a
  connection pooler in transaction mode?
- Should the first adapters run the contract suite against MySQL 8 as well?
- Should a keyset pagination cursor be part of the relation API in this release or
  the next one?
- Should PostgreSQL row-level security be offered through `with_connection`
  (RFC 003 asks the same question)?
- Should `after_commit` blocks that fail be retried by the job queue instead of
  only reported?
- Should identifiers be generated by the database, by the application as UUIDs,
  or both?

## Unresolved objections

None yet.

## Decision

| Field | Value |
|-------|-------|
| Outcome | Accepted (founding period) |
| Date | 2026-12-04 |
| Decided by | Kevin Saison (founding maintainer) |
| Votes | 1 for, 0 against |

**Reasons:** It settles the persistence contract before the first adapter is
written. It was accepted before the earliest decision date above: the 14-day
comment period did not run. Nobody else commented. The decider is also the
author, and declares no employer interest.
