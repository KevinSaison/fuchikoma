# RFC 002: Schema DSL for params, bodies, responses and props

| Field | Value |
|-------|-------|
| Status | Accepted (founding period) |
| Author | Kevin Saison (KevinSaison) |
| Pull request | None (single maintainer, see RFC 000) |
| Roadmap release | v0.0.3 |
| Comment period opened | 2026-12-02 |
| Earliest decision date | 2026-12-16 (opening date plus 14 days) |

## Summary

Fuchikoma gets one schema DSL, written once in Ruby, that does four jobs:
validating and coercing incoming data (query, form and JSON body), checking
outgoing data (responses and component props), producing an OpenAPI 3.1
document, and emitting RBS types. The core is our own code with no new runtime
dependency. Coercion is strict and explicit, unknown keys are rejected, and
every failure of incoming data is a structured error with a JSON Pointer path
and a stable code, sent to the client as a `422` `application/problem+json`
response.

## Motivation

The requirements document asks for a schema DSL for params, bodies, responses
and view props (F4), with validation, coercion, error messages and OpenAPI 3.1
output, and it states the principle "schema once, everywhere". If the same
declaration does not drive validation, documentation, types and the form
builder, they drift apart and the framework becomes one more place where the
API, its documentation and its types disagree.

The design has to settle questions that are hard to change later, because
every later feature builds on them (actions in v0.1.5, derived schemas in
v0.2.2, props in v0.3.1, forms in v0.3.5, TypeScript types in v0.7.0):

- what the input of a schema is, and what coercion is allowed for each source;
- what an error looks like, since clients and tests will depend on it;
- how one declaration maps to JSON Schema, OpenAPI and RBS without loss that
  surprises people;
- how to stay safe by default against oversized and hostile input.

Ruby's own conversion methods are too permissive to be used as they are. A
prototype written for this RFC checked them on Ruby 3.4:

- `Integer("0x1A", 16)` and `Integer("0b11")` accept prefixes, `Integer("1_000")`
  accepts underscores, `Integer(" 42 ")` accepts spaces, and `Integer(4.7)`
  returns `4` without complaint; `"12abc".to_i` returns `12`;
- `Time.iso8601` accepts a time without a zone and rolls an invalid day over;
- `Date.strptime` accepts trailing characters;
- `JSON.parse` keeps the last of two duplicate keys without a warning and
  accepts a deep nesting of 100 levels by default;
- `^` and `$` in a Ruby regular expression match at every line, so
  `/^\d+$/` accepts `"1\nrm -rf"`.

None of these is a bug in Ruby. They are the wrong tools for validating data
from outside the process.

### Non-goals

- Authorization and scopes: RFC 003. A schema never decides who may see or
  change a record.
- Persistence, and deriving schemas from a table definition: RFC 004 and
  v0.2.2.
- The HTTP router, the action base class and middleware (v0.1.5). This RFC
  defines the schema layer they will call.
- Translated messages. This RFC defines codes and an English default message;
  translation (v0.8) maps from the codes.
- The form builder, the component system and the TypeScript generator. They
  consume schemas; they are not designed here.

## Proposal

### Public interface

A schema is a class that inherits from `Fuchikoma::Schema`. Its body declares
fields.

```ruby
class AuthorSchema < Fuchikoma::Schema
  schema_name "Author"

  string :name, min: 1, max: 100
  string :email, format: :email, nullable: true
end

class CreateBook < Fuchikoma::Schema
  schema_name "CreateBook"

  string  :title, min: 1, max: 200
  string  :isbn, format: /\A\d{13}\z/, optional: true
  integer :year, min: 0, max: 2100, optional: true
  enum    :status, %w[draft published], default: "draft"
  array   :tags, of: string(max: 20), max: 10, default: []
  object  :author, AuthorSchema
  object  :publisher do
    string :name
  end
  time    :published_at, nullable: true
  date    :printed_on, optional: true
  float   :price, min: 0, optional: true
  boolean :available, default: true
  map     :metadata, of: string(max: 50), optional: true
end
```

Validating data returns a result. It never raises for bad input.

```ruby
result = CreateBook.call(params, source: :json)

if result.success?
  result.value   # frozen Hash with symbol keys, coerced, defaults applied
else
  result.errors  # frozen Array of Fuchikoma::Schema::Error
end

CreateBook.call!(params, source: :json) # raises Fuchikoma::Schema::InvalidError
```

#### Types

| Declaration | Ruby value | JSON Schema | RBS |
|-------------|------------|-------------|-----|
| `string` | `String` (UTF-8) | `type: string` | `String` |
| `integer` | `Integer`, 64-bit range | `type: integer`, `format: int64` | `Integer` |
| `float` | `Float`, finite | `type: number`, `format: double` | `Float` |
| `boolean` | `true` or `false` | `type: boolean` | `bool` |
| `time` | `Time`, in UTC | `type: string`, `format: date-time` | `Time` |
| `date` | `Date` | `type: string`, `format: date` | `Date` |
| `enum` | `String` among the listed values | `type: string`, `enum` | a union of string literals |
| `array of:` | `Array` | `type: array`, `items` | `Array[T]` |
| `map of:` | `Hash` with `String` keys | `type: object`, `additionalProperties` | `Hash[String, T]` |
| `object` | `Hash` with `Symbol` keys | `type: object`, `properties` | a record type |

The free-form key and value type is called `map`, not `hash`, because a class
method named `hash` would replace `Class#hash` and break schema classes used as
Hash keys and in sets.

#### Options

| Option | Meaning |
|--------|---------|
| `optional: true` | The key may be absent. The key is then left out of the value, unless the field also has a `default`, which wins. |
| `nullable: true` | The value may be `null`. The key is still required unless also `optional`. |
| `default: x` | Used when the key is absent. Must itself be valid for the field. A field with a default is optional in an input schema and required in an output schema. |
| `min:`, `max:` | Length for `string` and `array`, number of keys for `map`, value for `integer` and `float`. |
| `format:` | A named format (`:uuid`, `:email`) or a `Regexp`, for `string`. |
| `description:` | Free text, copied to the OpenAPI description. |

Absent and null are different things and the DSL keeps them apart:
`optional` is about the key, `nullable` is about the value.

#### Sources

The `source:` argument says where the data comes from, and therefore which
coercions are allowed. It defaults to `:json`.

| Source | Used for | Coercion |
|--------|----------|----------|
| `:json` | Parsed JSON bodies | None, apart from reading `time` and `date` text and the number rules below. A JSON string is not a number. |
| `:query` | Query strings | From strings, see below. |
| `:form` | `application/x-www-form-urlencoded` and multipart fields | Same as `:query`. |
| `:ruby` | Props and responses, already Ruby values | None, apart from the number rules below. `time` and `date` fields expect a `Time` and a `Date`. A wrong type is an error. |

Coercion from `:query` and `:form` is limited to the rules in this table and
nothing else:

| Target | Accepted text |
|--------|---------------|
| `integer` | `\A[+-]?\d+\z`, read in base 10 |
| `float` | `\A[+-]?(\d+(\.\d+)?|\.\d+)([eE][+-]?\d+)?\z`, and the result must be finite |
| `boolean` | exactly `true` or `false` |
| `array` | a single string becomes a one-element array |
| any type except `string` and `enum` | an empty string counts as an absent key (rule below) |

Hexadecimal and binary prefixes, underscores, spaces, `1e3` for an integer,
and `"yes"`, `"1"` or `"on"` for a boolean are errors in text.

**Numbers, whatever the source.** An `integer` field accepts an `Integer`, or a
`Float` with no fraction (`3.0` and the JSON number `1e3`, but not `3.5`), as
JSON Schema defines an integer, and returns an `Integer`. A `float` field
accepts an `Integer` or a `Float` and returns a `Float`. A number outside the
64-bit range is a `min` or `max` error. A `Float` that is not finite (the JSON
number `1e999` is read as infinity) is a `type` error.

**Time and date, whatever the source except `:ruby`.** The text is parsed by
Fuchikoma's own strict parser, not by `Time.iso8601`, which accepts a time
without a zone and rolls an invalid day over. `time` is the RFC 3339 form
`YYYY-MM-DDTHH:MM:SS`, optional fraction of 1 to 9 digits, then `Z` or
`+HH:MM` or `-HH:MM`, with an upper-case `T` and `Z`, hours 00 to 23, seconds
00 to 59 (a leap second is rejected) and a real calendar day. The result is a
`Time` in UTC. `date` is `YYYY-MM-DD` and a real calendar date.

**Empty text in `:query` and `:form`.** HTML forms send an empty string for an
empty field. For every type except `string` and `enum`, it is treated as if the
key were absent, before the other rules: a required field gives `required`, a
field with a default takes the default, an `optional` field is left out, and a
`nullable` field does not become `null`. `string` and `enum` are excluded
because an empty string can be a legitimate value (`min: 0`, or an enum that
lists `""`).

#### Errors

```ruby
Fuchikoma::Schema::Error = Data.define(:path, :code, :meta)
```

`path` is an array of keys and indexes, and its string form is a JSON Pointer
(RFC 6901): `~` is written `~0` and `/` is written `~1`, an array index is
written `/tags/0`, and the whole document is the empty string. A `required`
error points at the place where the key should be, such as `/author/name`. `code` is a symbol from a closed list, and `meta` carries the
constraint that failed, never the value that was sent. Key names that clients
choose do appear in pointers (`unknown_key`, `map` entries); a key longer than
256 characters is cut to 256 in the pointer.

| Code | Meaning | `meta` |
|------|---------|--------|
| `required` | A required key is absent. | none |
| `null` | A null where the field is not nullable. | none |
| `type` | Wrong type, or text that cannot be coerced. | `expected` |
| `unknown_key` | A key the schema does not declare. | none |
| `min` | Too short, too few, or too small. | `min` |
| `max` | Too long, too many, or too large. | `max` |
| `format` | A string that does not match its format. | none |
| `enum` | A value outside the list. | `values` |
| `encoding` | A string from `:query`, `:form` or `:ruby` that is not valid UTF-8. | none |
| `syntax` | The JSON body is not valid JSON or not valid UTF-8. Pointer is `""`. | none |
| `depth` | The JSON body is nested deeper than the limit. Pointer is `""`. | `max` |

A failed validation is sent as the problem details defined by RFC 9457, with
status `422`. The extension member `errors` lists every error, not only the
first one.

```json
{
  "type": "urn:fuchikoma:problem:validation-failed",
  "title": "Validation failed",
  "status": 422,
  "errors": [
    { "pointer": "/title", "code": "min", "detail": "must have at least 1 character", "min": 1 },
    { "pointer": "/year", "code": "type", "detail": "must be an integer", "expected": "integer" },
    { "pointer": "/author/extra", "code": "unknown_key", "detail": "is not a known key" }
  ]
}
```

The `code`, the `pointer` and the constraint members are the contract. The
`detail` text is English, meant for developers, and may change in a patch
release.

#### Generation

```ruby
CreateBook.json_schema(role: :input)   # JSON Schema 2020-12, as a Hash
CreateBook.json_schema(role: :output)
CreateBook.rbs                         # RBS source text for the value type
Fuchikoma::OpenAPI.document(...)       # OpenAPI 3.1 (v0.1.4)
```

Rules for the generated JSON Schema, which is also the OpenAPI 3.1 schema
because OpenAPI 3.1 uses JSON Schema 2020-12:

- A schema with a `schema_name` becomes an entry in `components/schemas` and is
  referenced with `$ref`; one without a name is inlined.
- `nullable: true` becomes a type array (`["string", "null"]`), never the
  OpenAPI 3.0 `nullable` keyword, and `null` is added to an `enum` list. Around a `$ref` it becomes `anyOf` with
  `{ "type": "null" }`.
- Unknown keys rejected becomes `additionalProperties: false`.
- The default limits (below) are written out as `maxLength`, `maxItems`,
  `maxProperties`, `minimum` and `maximum`, so the documentation shows the
  limits that are enforced.
- A `Regexp` is translated for ECMA-262, the dialect JSON Schema uses: the
  leading `\A` and the trailing `\z` are removed and the rest is written as
  `^(?:...)$`, so the document matches the whole string as Ruby does. A
  `Regexp` that cannot be translated is refused when the schema is declared,
  see below.
- `:uuid` emits `format: uuid`. `:email` emits a `pattern` that states its own
  rule and no `format`, because validators that assert `format: email` apply a
  stricter rule than ours.
- With `role: :output`, a field that has a default is listed as `required`,
  because the server always sends it.

The RBS output is a record type named `value` in the namespace of the schema:

```rbs
class CreateBook
  type value = { title: String, ?isbn: String, ?year: Integer,
                 status: ("draft" | "published"), tags: Array[String],
                 author: AuthorSchema::value, publisher: { name: String },
                 published_at: Time?, ?printed_on: Date, ?price: Float,
                 available: bool, ?metadata: Hash[String, String] }
end
```

The signatures of the public API:

```rbs
module Fuchikoma
  class Schema
    type source = :json | :query | :form | :ruby
    type role = :input | :output

    class Error
      attr_reader path: Array[String | Integer]
      attr_reader code: Symbol
      attr_reader meta: Hash[Symbol, untyped]
      def pointer: () -> String
    end

    class Result
      attr_reader value: Hash[Symbol, untyped]?
      attr_reader errors: Array[Error]
      def success?: () -> bool
    end

    class InvalidError < StandardError
      attr_reader errors: Array[Error]
    end

    def self.call: (untyped input, ?source: source) -> Result
    def self.call!: (untyped input, ?source: source) -> Hash[Symbol, untyped]
    def self.json_schema: (?role: role) -> Hash[String, untyped]
    def self.rbs: () -> String
  end
end
```

### Behaviour and errors

**All errors are reported.** Validation continues after the first failure, so
a client sees every problem in one round trip. Errors are ordered by the
declaration order of the fields; inside a field, array elements come by index
and `map` entries in input order; `unknown_key` errors of an object come after
the errors of its declared fields, in input order.

**Unknown keys are errors.** This is the default and it protects against mass
assignment: a client cannot slip in `admin: true` because the schema does not
list it. `unknown_keys :ignore` in the class body drops them instead, for
integrations that send extra data. The choice is per schema and visible in the
generated OpenAPI.

**Limits are on by default.** An unbounded string, array or map is a denial of
service waiting to happen, so each has a limit unless the author sets another.
The other types are bounded by nature:

| Field | Default limit |
|-------|---------------|
| `string` | 10,000 characters |
| `array` | 1,000 elements |
| `map` | 100 keys |
| `integer` | the 64-bit range |
| nesting depth of a body | 32 levels |

A schema author can raise or lower the limits of strings, arrays and maps with
`min:` and `max:`, and can lower the one of integers. The depth limit is
applied by the JSON body parser of the HTTP layer (lower than the 100 of the
standard library); a deeper body is rejected before validation with the same
`422` response and the code `depth`.

**Bytes and encoding.** The standard JSON parser accepts invalid UTF-8 inside
strings, so the HTTP layer checks that the raw body is valid UTF-8 before
parsing, and a body that is not is a `syntax` error. For `:query`, `:form` and
`:ruby`, a string that is not valid UTF-8 is an `encoding` error, checked before
any other rule on that string. The check is done on the string, not with a
regular expression, so a bad encoding never reaches a pattern.

**Regular expressions.** A `Regexp` given to `format:` is matched against the
whole string, as if it were wrapped in `\A` and `\z`. Ruby's `^` and `$` match at
every line and mean something else in ECMA-262, so they are refused: write `\A`
at the very start and `\z` at the very end, or nothing, since the match is
anchored anyway. The pattern may use only constructs that mean the same in Ruby
and in ECMA-262: literal characters, bracket expressions, `\d \D \w \W \b \B`,
groups `( )` and `(?: )`, alternation, greedy and lazy quantifiers, and the
lookaheads `(?= )` and `(?! )`. Anything else (`.`, `\s`, `\h`, `\Z`, `\G`, `\K`,
`\R`, `\X`, POSIX brackets, `\p{...}`, lookbehind, atomic groups, possessive
quantifiers, backreferences, inline flags and the literal flags `/i /m /x`) is
refused. The pattern must also satisfy `Regexp.linear_time?`, which excludes
patterns with backreferences, though not every slow pattern: it is a safety net
on top of the subset above, not a proof. A `Regexp` that breaks a rule raises
`ArgumentError` when the class is loaded, not when the first request arrives.
`Regexp.timeout` is a process-wide setting and is left alone.

**Named formats.** `:uuid` is the canonical 8-4-4-4-12 form, in hexadecimal of either case.
`:email` is deliberately loose: one `@`, a local part up to 64 characters and a
domain up to 253, with no space or control character. Whether an address really exists is only known by
sending a message to it, so the schema does not pretend to know.

**Output and props, which are `:ruby` sources.** Nothing is coerced, and
defaults are applied, so an output always contains its defaulted fields. In
development and test, an object that does not match its schema raises
`Fuchikoma::Schema::InvalidError`, so the error shows up in the developer's
feedback loop. In production the server logs the errors with their pointers,
increments a metric, and sends the response anyway, because the client should
not be punished for a server bug and the data was already computed; a
production application can choose `:raise` instead. Errors never include the
rejected values, so a secret in a response cannot leak into a log through this
path.

**Results are frozen.** `result.value` and every error are frozen, so they can
be passed between fibers and kept without copying.

**Schemas are frozen at load.** The class body runs once, and the result is
read-only, so a schema can be shared by every fiber of the process.

## Impact

### Concurrency

Validation is pure computation on data already in memory. It makes no system
call and never yields the fiber. The default limits bound its cost: a throwaway
prototype validated a body of about 16 KB in about 0.06 ms per call, and the
acceptance criteria include a measurement with a payload of 1 MiB, the size
this RFC assumes the HTTP layer will cap bodies at by default. A schema holds no mutable state, so it is safe to share
across fibers and threads. Loading a schema (running its class body) happens at
boot, not per request.

JSON parsing of a large body is also CPU work on the loop. The body size limit
belongs to the HTTP layer and is not decided here; this RFC only assumes a
limit exists.

### Security and scopes

- Rejecting unknown keys and bounding every field are the default, so the safe
  behaviour needs no configuration.
- Error messages and `meta` never contain the submitted value.
- A schema cannot read, set or bypass a scope. In particular, the identity that
  RFC 003 will call the scope never comes from a schema input: a client cannot
  send the key that selects its own tenant, because actions take that from the
  scope object, not from the parsed data. RFC 003 describes the contract; this
  RFC commits to never having a schema field that populates the scope.
- Validation happens before the action runs, so an action only ever sees data
  that passed. It does not replace authorization, which happens after.

### Dependencies

No new runtime dependency. The core uses `json`, `time` and `date`, which ship
with Ruby. The runtime dependency count stays at the one introduced by RFC 001.

A development dependency, `json_schemer`, is proposed so that the test suite
can check that the generated documents are valid. It is added with the
implementation in v0.1.4, with its own entry in `DEPENDENCIES.md`, not by this
RFC. It is under the MIT licence and is not shipped with the gem.

### Compatibility

There is nothing to migrate: no schema code exists yet.

- Supported Ruby: 3.4 and later, as in RFC 001. `Data.define` and endless
  methods are available there.
- The error codes, the `pointer` format and the shape of the `422` response are
  public API from the first release that ships them, and follow semantic
  versioning from 1.0.0. Before 1.0.0, a change is announced in the changelog.
- Generated documents follow OpenAPI 3.1. Version 3.2 of the specification
  exists; moving to it is a separate decision, because it changes what the
  output means for tools that read it.

## Acceptance criteria

The criteria are met over several releases: 1 to 6, 8, 9 (limits only), 10, 14
and 16 in v0.1.3; 11 and 12 in v0.1.4; 7, 9 (depth) and 15 in v0.1.5; 13 in
v0.2.4.

1. A `Fuchikoma::Schema` subclass can declare each type of the type table with
   each option of the option table, and the declarations run on Ruby 3.4.
2. For each row of the coercion table, a test shows the accepted text and at
   least one rejected text for each way it can fail. The rejected texts include
   `0x1A`, `1_000`, `" 42"`, `"4.7"` for an integer, `"yes"` and `"1"` for a
   boolean, a time without an offset, `T24:00:00Z`, a leap second, `2026-02-30`
   and a date followed by extra characters.
3. A property-based test generates random strings and values and checks that
   coercion never raises. For integers, a test covers `-2^63`, `2^63 - 1`, the
   values just outside, `-0`, `+5` and `007` (read as 7, in base 10), and a random
   sample checks that coercing `n.to_s` gives `n`.
4. A `:json` source never coerces text to a number or a boolean: a string in a
   number field is a `type` error.
5. Every error carries a pointer that follows RFC 6901 and points to the faulty
   place in the input, or to the place where a missing key should be. The test
   uses nested objects, arrays, and keys that contain `/` and `~`.
6. A body with several faults produces all the errors, in the order the
   behaviour section defines.
7. The `422` response is valid `application/problem+json` with the members
   shown above, and contains no submitted value. Key names appear only in
   pointers, cut at 256 characters.
8. Unknown keys are rejected by default, accepted and dropped with
   `unknown_keys :ignore`, and the generated schema shows `additionalProperties`
   accordingly.
9. The default limits of the limits table are enforced, and the JSON body
   parser rejects a nesting above 32 levels with `422` and the code `depth`.
10. A `Regexp` that uses `^` or `$`, a construct outside the allowed subset, or a
    backreference such as `/(a)\1/` raises `ArgumentError` when the class
    loads. A pattern written with `\A` and `\z` does not accept `"1\nx"`, and its
    generated form `^(?:...)$` is accepted by a JSON Schema validator.
11. `json_schema` output validates against the JSON Schema 2020-12 metaschema,
    and a document built from the schemas of an example application validates
    against the official OpenAPI 3.1 schema, using `json_schemer` in the test
    suite.
12. For the example schemas, a valid instance validates against the generated
    JSON Schema, and an invalid one does not, so the Ruby validator and the
    document agree. The examples include a `Regexp` without anchors, a nullable
    enum, an optional field with a default, and `:email`.
13. `rbs` output is accepted by `rbs parse`, and `rbs validate` accepts the
    generated type together with the signatures of Fuchikoma.
14. Validating a body of 1 MiB, nested to the maximum depth, takes less than
    100 ms on the reference machine, and running it under a fiber scheduler
    that fails the test on any hook call shows that it makes no blocking call.
15. Response and props validation raises in development and test, and logs
    without sending the errors to the client in production.
16. `DEPENDENCIES.md` still lists no new runtime dependency after the
    implementation.

## Drawbacks

- We write and maintain a validation library, with all that implies: edge cases,
  security fixes and documentation. This is a deliberate trade for a small
  dependency tree and for control over the error format, but it is real work.
- Strict coercion will surprise people who expect Rails-like leniency. A client
  that sends `"yes"` for a boolean gets an error. This is intended, and the
  error says what was expected.
- Rejecting unknown keys by default makes it harder to add a field to a
  client before the server knows it. Older clients that send removed fields
  break; `unknown_keys :ignore` is the workaround.
- A single DSL for input and output means some options only make sense in one
  direction (`default` is the example), and the DSL has to explain it.
- The `:email` format is loose and will accept addresses that do not exist.
- Generating RBS from a runtime declaration adds a build step, and the file can
  go stale if people forget to regenerate it. The command must be easy and
  checked in CI.

## Alternatives considered

- **dry-schema, dry-types and dry-logic.** A mature design with a similar
  scope. At the versions inspected for this RFC, dry-schema alone declares seven
  direct runtime gems, which does not fit a core with a budget of fewer than
  fifteen runtime gems shared by everything. The dry types also coerce more
  permissively than what is proposed here. We keep their idea of separating
  coercion from rules, but not the dependency.
- **ActiveModel validations or Rails strong parameters.** They bring Rails into
  a framework meant to run next to it, not on it, and they describe the object
  after it has been built, not the data at the boundary.
- **Write JSON Schema or OpenAPI by hand and generate Ruby from it.** The
  documents are the most portable form, but they are verbose, they do not
  express Ruby types such as `Time` and `Date`, and writing JSON by hand in a
  Ruby framework is exactly the duplication this RFC removes.
- **Use only RBS or type annotations.** RBS has no runtime. It cannot check data
  that arrives from a socket.
- **Comments that generate OpenAPI**, as Rage does. They are cheap to start with
  but they do not validate anything, and the comment and the code can disagree.
- **Use Ruby's `Data` or `Struct` as the schema.** They have no way to say
  optional, nullable, limits or formats, and they raise on construction instead
  of listing every error.
- **Lenient coercion with `Integer()` and `Float()`.** Less code, but it
  accepts the inputs listed in the Motivation.
- **Pydantic-style classes with type annotations.** Ruby has no runtime type
  annotations to read, so the declaration needs its own methods anyway.

## Open questions

- Should a `:json` body with duplicate keys be rejected? The standard parser
  keeps the last one silently, and rejecting means a custom parse step or a
  check on the raw text.
- Should `boolean` accept `"1"`, `"0"` and `"on"` from `:form`, for HTML
  checkboxes? The proposal says no; the form builder (v0.3.5) may need a
  solution of its own.
- Is a single string becoming a one-element array right for `:query`, or should
  the router require `tags[]=a`?
- Should the validation failure `type` be a URN, as proposed, or a URL on a
  documentation site once one exists?
- Should the error list be capped (for example, at 100 errors) so a hostile
  body cannot create a very large response?
- Are the default limits (10,000, 1,000, 100 and 32) good ones?
- Should numbers be limited more tightly than 64 bits, since a JavaScript
  client loses precision above 2^53?
- Should a schema be able to extend or compose another (`merge`, `pick`,
  `omit`) in this release, or later, with the derived schemas of v0.2.2?
- Should `time` keep the original offset instead of converting to UTC?
- Which other named formats are needed first (`:uri`, `:slug`, `:ipv4`)?
- Should response validation in production be sampled to limit its cost?
- How can `call!` return the schema's own `value` type to Steep, for example
  with a generated overload for each schema?
- Is 1 MiB the right default body limit to assume for the HTTP layer?

## Unresolved objections

None yet.

## Decision

| Field | Value |
|-------|-------|
| Outcome | Accepted (founding period) |
| Date | 2026-12-04 |
| Decided by | Kevin Saison (founding maintainer) |
| Votes | 1 for, 0 against |

**Reasons:** It settles how contracts are declared before the schema releases
are written. It was accepted before the earliest decision date above: the
14-day comment period did not run. Nobody else commented. The decider is also
the author, and declares no employer interest.
