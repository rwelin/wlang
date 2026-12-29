> **Design record.** This is the approved design for code as data, kept as written (user decisions of 2026-12-29: invocation `@m(args)`; w1-only implementation with stage0 parsing the syntax and reporting E0001; plus milestone M7, instrumentation in `std/prof` and the removal of `#zone`/`#count`). The normative text is `spec.md` §24 and the sections it amends; where they differ, the spec wins. `design.md` §8a lists the points the spec resolved differently or added (trailing block arguments, `?type` in compile-time-only code, the retirement of E0424, …), §8b the rule for language features versus standard macros, and §16.1 the milestones.

# W code as data: decision

Status: proposal for the spec (new §24 "Code as data", `[later]`), with amendments to §0.4, §0.5, §2, §3, §6, §13, §17, §20, §21 and the appendices. Nothing here is implemented. Rule IDs and diagnostic codes were checked against `docs/spec.md` (Appendix C and D) as of `ca98467`.

---

## 1. Decision

W gets **syntactic, hygienic, explicitly invoked macros over a normative syntax tree**, plus **inert tags** and **user lints over a read-only typed view**. In short:

1. **`code` is a predeclared compile-time-only type**, like `type`. Its values are opaque handles to immutable syntax trees owned by the compiler. `std/ast` decodes a handle one level at a time into a plain W union `ast.Node`, whose children are again `code`, and `ast.make` builds a handle from a `Node`. This is the `@typeInfo`/`@Type` pair of Zig, applied to syntax. The `Node` set mirrors the grammar of §3, one variant per construct. It is normative and versioned (`ast.VERSION`), and it is independent of any compiler's internal tree.
2. **Quasi-quotes**: `#quote(e)` gives an expression, and `#quote { … }` gives a list of statements, declarations or case clauses. Inside a quote, `$(e)` splices a value: a `code` value goes in as a subtree, a string in a name position becomes an identifier, and any other compile-time value becomes a literal or a direct type reference. `$(..e)` splices a list.
3. **A macro is an ordinary module-scope function that returns `code`**, or `(code, Error(D))` to report a failure. It is invoked with **`@m(args)`**, which is marked, LL(1) and has no other meaning. For a parameter of type `code`, the argument's *syntax* is passed. For any other parameter, the argument is evaluated at compile time, as for a `$` argument. `@m(args)` is sugar for `#insert m(…)`, and `#insert e` remains the one primitive: it splices a compile-time `code` value. An invocation can appear in three positions: expression (or type), statement, and module scope. No transform modifies existing code. The only way to "change" code is an expression macro that wraps the syntax handed to it, such as a function literal: `@prof.zoned("parse", fn …)`. This is local, visible at the site and opt-in.
4. **Hygiene by marks.** By default an identifier written in a quote resolves at the *definition site*: the quote's module scope plus bindings made by the same expansion. It can never capture a user binding or be captured by one. Argument syntax keeps its use-site meaning. The explicit escape is to build an identifier from a string (`ast.ident("x")`, or `$(s)` with a `string` in a name position), which then means what it would mean at the use site. `ast.fresh` gives fresh names. Access rights (`pub`, internal fields) follow the identifier's origin: definition-site names may use the macro module's private declarations, and use-site names have the invoking module's rights.
5. **Phasing is demand-driven, with zero cost when unused.** Expression and statement invocations expand when the checker reaches them, inside the body's own job. Module-scope invocations are units of the declaration phase. A module-scope name lookup that *misses* (it would be E0301 or E0312) waits for the pending module-scope expansions of that module. Lookups that hit never wait, so modules without module-scope invocations never wait at all. Typed reflection is `type_info(T)` and friends, plus tag and declaration-syntax queries, and these use the existing suspension and E0907 cycle rules. Macros never see the types of expressions: they are syntax functions. Lints see types.
6. **Compile-time-only functions** are needed so that compile-time code can hold `type` and `code` values in locals. A function is compile-time-only if it is a type function, if its signature mentions `type` or `code` outside `$` parameters, or if it calls such a function. Such a function may have locals, fields and non-`$` parameters of these types. Calling it from code needed at run time is E0485. This extends today's rule, which forbids even a `type` local in a type function. Without it, `type_info` is unusable.
7. **Tags**: `#tag e` before a declaration, field, enum member or union variant attaches a compile-time value to it, for example `#tag json.name("label")` or `#tag lints.no_alloc`. A tag has no meaning of its own. Macros and lints read tags through typed queries (`ast.field_tag(T, i, json.Name) -> ?json.Name`).
8. **Lints**: `#lint e` at module scope enables a lint for that module, where `e` is a compile-time `lint.Lint` value. The lint is ordinary W code, `run(v: *lint.View, a: *Allocator, d: *diag.Sink)`. It runs after the whole program has been checked without errors, once per (lint, module), in parallel. It sees the module's declarations, bodies and expansions with checked types, resolved names, tags, doc comments and purity. It reads other modules through recorded queries, and those reads become part of its cache key. Lints report through `diag.Sink`, the "many reports per call" role that the error-detail decision gave it. A report is a **warning** unless the lint is denied. In `--diag-format=codes` its code is the canonical name of the reporting error constant, for example `tools/lints.Allocates`.
9. **Determinism and caching**: an expansion is one compile-time evaluation (§13.5: isolated, deterministic, step-limited). Positions and hygiene marks are not observable to macros, so an expansion's cache key is (the macro's IR closure, the argument syntax without positions, the non-code argument values, the recorded queries and `#system` reads). Edits elsewhere in a file do not invalidate it.
10. **`#insert "string"` is replaced** by `#insert` of `code`. `ast.parse_expr`/`ast.parse_list` turn a string into code where that is really wanted.

### The orchestrator's sketch, item by item

| Sketch | Decision | Why |
|---|---|---|
| `#quote { … }` → `code` | **kept**, plus `#quote(e)` for expressions and `$( )` / `$(..)` splices | Statements and expressions need different parse entry points to stay LL(1). |
| std/ast nodes as plain W structs/unions | **kept as the *view***: `ast.Node` is a plain union, but trees are opaque `code` handles decoded one level at a time | Constants cannot hold slices (`decl.const.no_refs`), and handles are 4 bytes to pass, hash and cache. Program text is a *view* over the compiler's flat AST, never copied, and decoding needs no allocator. |
| macros = ordinary compile-time functions, `#insert m(args)` | **kept**, with the marked sugar `@m(args)` that quotes `code`-typed arguments | Writing `#insert check.eq(#quote(a), #quote(b))` at every use would be unbearable. Type-directed auto-quoting at *ordinary* calls (Jai, Nim) would give `m(x)` two meanings. `@` marks the one place where quoting happens. |
| hygienic by default, explicit escape | **kept** (marks; escape = identifiers from strings) | — |
| annotation macros (`#tag derive_json`) hand the declaration to a generator | **replaced**: tags are inert data; derive is the explicit declaration macro `@json.derive(Point, write_point, read_point)` | Nothing runs because of a tag. Derive works for any type (other modules' types, `List(int)`). Generated names are written at the site and can be found with grep. There are no ordering questions between several annotations on one declaration. |
| typed queries via `type_info`, using suspension | **kept**, plus compile-time-only functions (item 6) | — |
| lints: read-only views after checking, `diag.Sink`, cached per module | **kept**, plus `#lint`, warnings, codes = error names, cross-module reads recorded | Gives zero cost when unused, and per-module caching that stays correct across modules. |
| expansions pure and cached by inputs | **kept**; positions and marks are made unobservable so the keys stay stable | — |

### Rationale against the requirements

- **Cost only when used.** Every new mechanism is triggered by a token that the parser sees: `@`, `#insert`, `#quote`, `#tag`, `#lint`. Without them, no new phase runs. There are no tag tables, no lint phase, and no waiting lookups (§6.1 lists the exact branches).
- **Rewritable from the spec.** The tree format users see is `std/ast` (a normative W union over the §3 grammar, versioned), together with the canonical text format `ast.format`, the exact `ast.source`, and normative locations for diagnostics and traps in generated code. w1's 20-byte nodes stay private.
- **Fast compiler.** Expansions run inside the job that reaches them, and module-scope expansions are jobs. Lints are per-(lint, module) jobs after checking that can overlap with lowering. There is no global rewrite pass, and Jai's "every declaration goes through the metaprogram" loop was rejected (§8).
- **LL(1).** The new constructs start with distinct tokens (`@`, `$(`, `#quote`, `#tag`, `#lint`). Name splices use the same cover technique that `SimpleStmt` already uses (§4).
- **Explicit.** Invocation is marked. Generated names are written at the site or come from strings that the macro visibly makes. Capabilities stay explicit: a macro gets `#system` only if the invocation passes it, and a lint gets its `View`, allocator and sink as parameters.
- **Deterministic and sandboxed.** Expansions and lint runs are compile-time evaluations under §13.5, with `#system` only as an explicit argument.
- **Profiling.** Each expansion and lint run is a zone in `--profile-compiler`. `#zone` inside macros records into the compiler profile (`instr.ct`). A deterministic counts-only summary (`--profile-compiler-summary`) finds macros that are expensive or run too often.

---

## 2. The design in full

### 2.1 Code values

- `code` is a universe type. Its values exist only at compile time (E0485 at run time). The zero value is the **absent** code. `code` is zeroable, so detail types and structs can hold it. There are no operators on `code`: `ast.equal` compares structure.
- A code value is one of three things:
  - a **view of program text**: any node of any loaded file, obtained from macro arguments, `ast.decl_of(T)` or a lint view;
  - a **synthetic node**, made by `#quote`, `ast.make` or the other constructors;
  - a **list** (`ast.len`, `ast.at`, `ast.list`, `ast.push`, `ast.concat`).

  Handles are immutable. `ast.push` is persistent, and amortised O(1) when the list being extended is the most recent extension of its storage (the Go-append trick is safe here because older handles see only their own prefix).
- Inspection: `ast.node(c) -> ast.Node` returns one level, with every child as `code` and list children as list handles. Decoding allocates nothing in the evaluation's heap. Strings such as names and literal values are compiler-owned and immutable, like `type_name` results.
- Construction: `ast.make(n: ast.Node) -> code requires ast.valid(n)`. `valid` checks the categories of the children against the table in §5.1, the identifier spelling, and the shape restrictions of §3 that do not need a symbol table. A violation is a `requires` trap, which at compile time is E0901 at the invocation, with the trap report.
- Values to code: `ast.value(v)` turns a compile-time value into a typed constant node: numbers, `bool`, `rune`, enums, `Error`, function values and aggregates of materialisable values. Its type is exactly `v`'s type, and it is comptime-known. A `string` becomes a `string_lit` node, and a `type` becomes a `type_ref` node, which denotes the type directly without any name lookup. Untyped literals are built with `ast.int_lit`, `ast.float_lit`, `ast.char_lit` and `ast.string_lit`.
- Text: `ast.source(c) -> ?string` returns the exact program-text bytes of an unmodified program-text node, from its first token to its last. `ast.text(c)` returns the source if there is one, and otherwise `ast.format(c)`, the normative one-line canonical text (§3.10). `ast.parse_expr` and `ast.parse_list` parse a string with the §3 grammar. Their identifiers have use-site context, and a syntax error is returned as `Error(ast.ParseDetail)`, not as a compile error.
- Positions are **not observable to macros**. No API returns a line or column, which keeps expansions cacheable. Positions travel with the handles. `ast.with_pos(c, like)` copies `like`'s position onto `c`, for example to blame a test-table row. Lints, which are keyed by module content anyway, read locations through `lint.loc`.

### 2.2 Quotes and splices

```
q1 := #quote(a + f(b))                      // expression
q2 := #quote { x := 1; y := x * 2 }         // list: statements
q3 := #quote { pub $(name) :: fn(v: $(T)) -> string { switch v { $(..cases) } } }   // declarations
q4 := #quote { case .$(m): return $(m) }    // case clauses
```

- `$(e)` is evaluated when the quote is evaluated, as an ordinary expression of the enclosing compile-time function, left to right in source order. What it becomes depends on its type and its position (rule `code.quote.convert`):

| `e` has type | in an expression or type position | in a name position | in a STRING position (`test` name, `assert` message) |
|---|---|---|---|
| `code` | the node (category checked, E0922 / `requires` trap) | must be an `ident` node | must be a `string_lit` node |
| `string` | `string_lit` | identifier with **use-site** context (`ast.ident`) | that string |
| `type` | `type_ref` | — | — |
| any other materialisable type | `ast.value(e)` | — | — |
| anything else | E0924 | E0924 | E0924 |

- `$(..e)`, where `e` is `[]code` or a list `code`, splices the items into a list position: arguments, elements, return values, parameters, results, fields, members, variants, statements, quote items, or the leading cases of a `switch`.
- Free identifiers in a quote are never looked up when the quote is written. Quoted code is syntax. Only the `$( )` operands are checked, and they are checked as ordinary expressions. Quotes do not nest (E0223), and `$(` outside a quote is E0222.
- A quote inside a generic or type function is evaluated per instantiation, like any expression.

### 2.3 Invocation

```
@check.eq(sum(xs), 6)                       // statement position: expands to statements
err := @fmtx.print(sys.stdout, "x = {x}\n") // expression position: expands to an expression
@json.derive(Point, write_point, read_point) // module scope: expands to declarations
#insert TABLE_DECLS                          // splice an existing code value
```

- `@P(args)`: `P` is `IDENT { "." IDENT }` and must resolve to a **module-scope function** whose result is `code` or `(code, Error(D))` (E0920).
- Arguments are matched to parameters as in a call (E0460, E0461; a spread is E0481):
  - a parameter of type `code` receives the argument's syntax, which is neither checked nor evaluated;
  - a parameter `..code` receives the syntax of each remaining argument;
  - for any other parameter, the argument is checked against the parameter's type (inferred as in §12.2 for `$` parameters) and evaluated at compile time. It must be comptime-known (E0486), or be or contain `#system`.
- The whole invocation is **one compile-time evaluation** of the call. Traps and limits are E0901–E0903 at the invocation. If the error result is not `ok`, the expansion fails with E0921, located by `macro.loc.rule` at `D.at` when `D` is `ast.Failure`, and otherwise at the invocation.
- Category (`macro.splice.category`, E0922):
  - in an expression or type position, the result must be an expression;
  - in statement position, it may be an expression (it becomes an expression statement, and `stmt.expr.call` applies), a statement, a list of statements, or absent. List items replace the invocation in the enclosing statement list; no new scope is opened;
  - at module scope, it may be a declaration (`const_decl`, `test_decl`, including nested invocations), a list of them, or absent.
- The spliced code is checked **in place of the invocation**, as if written there, subject to hygiene.

### 2.4 Hygiene

Every identifier in a code value has a **context**:

- **use-site**: argument syntax; identifiers made by `ast.ident(s)`, by `$(s)` with a string in a name position, or by `ast.parse_*`. A use-site identifier behaves exactly as if the user had written it at the invocation. It can bind names the user then sees, and it can refer to the user's locals.
- **quote (M)**: written literally in a `#quote` in module M. When an expansion is spliced, every quote identifier in the result that has no mark yet receives that expansion's **mark** k. Identifiers that arrived through arguments from an outer expansion already have a mark and keep it. A quote identifier (M, k) resolves:
  - first, to bindings made in generated code by an identifier with the same name and the same (M, k), under the normal block rules;
  - otherwise, in **M's module scope**, then the universe.

  It never resolves in the invoking block or the invoking module (unless M is that module).
- **fresh**: from `ast.fresh(base)`. Each call makes a new context, and the identifier resolves only to bindings made with that same fresh identifier.

Consequences:

- Two `@check.eq` in one block each declare their own `left`, so neither collides with the other (no E0304) or with a user `left`.
- A macro module can call its private helpers from generated code. `#quote(write_value(w, x))` in `std/json` resolves `write_value` in `std/json`, even though it is not `pub`, and needs no import in the user's module. **Access rights follow the context.** The `mod.vis.*` checks for an identifier, and for a field, member or variant name, are made from M for quote context and from the invoking module for use-site and fresh context. A composite literal (E0315) is checked from the module where the literal node was written.
- `v.$(f.name)` in a derive is a use-site field name, so the derive can read internal fields exactly when it is invoked in the struct's own module. That is W's ordinary visibility rule. `v.x` written literally in the quote is checked from the macro's module, so an internal field `x` there is E0314.
- A module-scope declaration whose name has quote context is a **hidden declaration**. It lives in the invoking module, only identifiers with its context can name it, and it may not be `pub` (E0923). Its canonical and display name is `NAME@K`, where K is the module's expansion ordinal (§3.6). This gives derives private helper tables without polluting the namespace.
- In nested expansions, `ast.ident` inside macro B takes the context of B's callee name, the `B` in `@B`. If A's quote contains `@B(…)`, B's use-site names therefore resolve the way A's quote names do (the Racket rule, simplified).

### 2.5 Phasing with the checker

```
parse (per file, parallel) ── sets per-module flags: has module-scope invocations / tags / #lint
  │
declare module scopes (static names)
  │
declaration phase ── module-scope invocations are units; expanding one splices into the module's
  │                  synthetic file and declares its names; lookups that miss wait (below)
bodies (parallel jobs) ── @/#insert in bodies expand when checking reaches them, in checking order,
  │                       in the body's own job; each expansion's result is checked in place
purity + compile-time-only fixpoint (one pass over the existing call edges), constant-argument requires, main
  │
lints (only if any #lint and --lint≠off) ── per (lint, module) jobs, parallel, cached;
  │                                          may overlap lowering; deny-reports discard the output
lowering / codegen — unchanged; backends see ordinary checked code
```

- **Waiting lookups** (`macro.phase.lookup`). An unqualified module-scope lookup in module M, or a selection `m.X` of M, that finds neither a declaration nor a universe name waits while M has unexpanded module-scope invocations. Only after they are all expanded does it become E0301 or E0312. Universe names cannot be redeclared at module scope (E0303), and module scopes have no shadowing, so a lookup that hits can never change its answer later. Only misses wait.
- **Cycles.** An expansion needs the macro's body checked, its non-code arguments evaluated, and the results of its queries (`type_info`, `ast.decl_of`, tags). If any of these depends on that expansion, it is E0907 (`ct.cycle`), at the invocation of the first expansion on the cycle in (display path, position) order. One example is `@json.derive(Point, …)` where a field type of `Point` is itself generated by this invocation. Another is a macro defined in the module that uses it, where checking the macro's body needs the expansion.
- **Generics.** An invocation in a generic body is expanded per instantiation, because its non-code arguments may mention `$` names. The result is checked per instantiation, as the body is. A syntax-only macro therefore gives the same key for every instantiation and, with memoisation, runs once.
- **Order.** Generated declarations are located at their invocation for every ordering rule: `decl.unique.module`, `diag.format.order`, test order (§19), and E0907/E0309 reporting. Within one expansion, they follow the result's order.
- **Typed reflection.** `type_info(T)` (§13.7, now specified) and its accessors need T complete. They suspend like any declaration dependency, and a cycle through them is E0907. Macros cannot ask for the type of an expression: arguments are syntax, checked only after splicing, in context. A macro that needs the type delegates to generated generic code (`write_value(w, v.x)` instantiates on the field's type) or takes a type argument. A typed-argument form is a possible later extension (§9); nothing in this design precludes it.

### 2.6 Diagnostics and locations in generated code

- **Location rule** (`macro.loc.rule`, which is normative for `--diag-format=codes` and for trap reports). A position is *direct* if it lies in program text outside any `#quote`. The location of a construct in generated code is its own position if that position is direct. That covers argument syntax, `ast.decl_of` syntax, and positions copied with `ast.with_pos` from such syntax. Otherwise the location is the location of the invocation that produced the construct: the `@` or `#insert` token if that is direct, and otherwise recursively up the chain. Hand-built nodes and parsed strings have no position, so they always map to the invocation.
- Errors keep their own codes: a type error in a derived function is still E0450, located at the invocation. Human output adds the chain and the quote position:

  ```
  shapes.w:12:1: error[E0450]: value of type string is not assignable to f64
    in the expansion of @json.derive at shapes.w:12:1
    written by the quote at std/json/derive.w:41:13
  ```

- **Units.** An expansion in a body belongs to the body's unit. A module-scope invocation is a unit, and so is each declaration it generates. That unit's location is the invocation. Identical `codes` lines are deduplicated, as they already are.
- **Traps** use the same rule (`trap.loc.generated`). The `condition:` line shows the source text for direct conditions, and `ast.format` text otherwise. The `called from` line uses the location rule. Display names follow §9.9, and hidden functions are `module.name@K`.
- **Limits**:
  - expansion nesting `limit.macro.depth` ≥ 64 (E0990);
  - nodes produced by one expansion `limit.macro.nodes` ≥ 2²⁰ (E0991);
  - each expansion and each lint run is one evaluation under `limit.ct.steps` and `limit.ct.heap` (E0902, E0903).

### 2.7 Tags

```
#tag lints.no_alloc
hash :: fn(s: string) -> u64 { … }

Point :: struct {
    x: f64
    #tag json.name("label")
    title: string
}
```

- `#tag e` is an item of the module-scope item list, of a field, member or variant list, or of a quote list. It applies to the next item that is not a tag, which must be a constant declaration, field, member or variant (E0224).
- `e` is evaluated at compile time as part of that item's unit (for fields, the type's declaration unit). Its type must be materialisable (§13.3) and not compile-time-only (E0912).
- Tags have no effect on meaning. They are read by:
  - `ast.type_tag(T, Tag) -> ?Tag`, for tags on the declaration that created a nominal type T;
  - `ast.field_tag(T, i, Tag)`, `ast.member_tag(T, i, Tag)` and `ast.variant_tag(T, i, Tag)`;
  - `lint.tag(v, decl, Tag)` and `lint.has_tag(v, decl, Tag)`.

  Each returns the first tag whose value has type `Tag`. The idiom for a marker tag is a constant of an empty struct: `pub no_alloc :: NoAlloc.{}`.
- **Doc comments** (`lex.comment.doc`, needed by lint (g) and handy for derives). The doc comment of a module-scope declaration, field, member or variant is the run of comment-only lines directly above it (above its tags, if it has any), with no blank line in between. `ast.doc(c) -> ?string` reads it. It is computed from the source bytes on demand, so it costs nothing otherwise.

### 2.8 Lints

```
// in the module to be linted
lints :: import "tools/lints"
#lint lints.no_alloc_check
#lint lint.deny(lints.documented)       // reports of this lint are errors
```

- `#lint e` at module scope, where `e` is a compile-time `lint.Lint` (E0450, E0486). It enables the lint for the module that contains the item. Enabling the same `Lint` value twice runs it once. Project-wide policy goes in the build program later (§20.2 `[later]`): enabling a lint there is the same as a `#lint` in each module it selects.
- **When.** Only when the whole program has been checked without errors. Lints never see broken code, and they cannot affect error reporting.
- **What they see** (`std/lint`, §5.3). They see the module's items in order, including invocations and their checked expansions (`lint.expansion`). For each node of non-generic code they can query:
  - the checked type (`lint.type_of`);
  - the type that a type expression denotes (`lint.denoted`);
  - the resolution of names (`lint.target`);
  - the directly called declaration (`lint.callee`);
  - tags, doc comments and purity (§9.8).

  Declarations of other modules can be read the same way, and every such read is recorded. In generic bodies only syntax and `target` of non-dependent names are available in this version.
- **Reporting.** The lint calls `diag.report(d, err, loc, msg)` on the compiler-provided sink, where `err` is a declared error constant (passing `ok` is a `requires` trap) and `loc` comes from `lint.loc(v, node)`, which applies the location rule. Each call produces one diagnostic. There is no limit per unit, and identical lines are deduplicated.
- **Severity.** Reports are **warnings**. They do not change the exit status, and the program still builds and runs. They are errors (`diag.report.status` applies) when the lint was enabled with `lint.deny(l)` or under `--lint=deny`. `--lint=off` runs no lint; tags are still checked.
- **Codes.** In `--diag-format=codes` a lint diagnostic is `PATH:LINE:COL: NAME`, where NAME is `error_name(err)` (e.g. `tools/lints.Allocates`). It is sorted together with any other lines (`diag.format.order`). E-codes stay reserved for the language: a user lint can never collide with one, and its name is unique by construction, because it is a canonical declaration name.
- **Isolation.** A lint run is a compile-time evaluation: deterministic, step-limited, with an allocator that is the evaluation's private heap. A lint that traps is E0901 at the `#lint` operand. Lints cannot change the program (`lint.no_effect`).

### 2.9 Interaction with existing features

| Feature | Interaction |
|---|---|
| Purity (§9.8) | Generated code's purity is inferred as usual (`#zone`/`#count` stay pure). All `std/ast` and `std/lint` functions are pure, so macros' own contracts can use them (`requires ast.is_expr(a)`). A `value` node holding a function denotes it as a constant, so a call through it is a *direct* call, not a call through a function value. |
| Contracts (§9.5) | A macro's `requires` is evaluated at the invocation, and a violation is E0901 with the report. **Guidance:** use `requires` for misuse by the macro's author, and return `ast.Failure` for user errors, to get a good location and message. Generated functions may carry contracts. Constant-argument clauses apply to them normally, and since `fmt.print`'s count check sees generated literal formats, `@fmtx.print` is verified twice. |
| Error details (§10.5) | Macros fail through `(code, Error(ast.Failure))`, where `Failure :: struct { at: code; note: string }`. The N+1 binding and the `return _, Err, Failure.{…}` idiom apply unchanged. `ast.parse_*` returns `Error(ast.ParseDetail)`. Lints use `diag.Sink`, which is the role the error-detail decision left it (many reports per call). |
| `#run`, constants, type functions | None is subsumed. `#run` computes **values**, type functions compute **types**, and macros compute **syntax**. `code` constants (`Q :: #quote(…)`) are ordinary compile-time constants. `#insert` of strings is replaced (§13.8). Rule of thumb: compute data with `#run`, and use a macro only when the *shape* of the code depends on the input. |
| Generics (§12) | Use generics when the code is uniform over types: one body checked per instantiation gives errors in the generic's own text and no expansion step. Use macros when the code depends on structure (one statement per field or member), when you need syntax (source text, names written by the user, a DSL), or when new declarations are needed. W has no `inline for` (§8), so "loop over fields generating code" is exactly the macro case. Macros can delegate to generics (`write_value(w, x: $V)`) for the per-type part. |
| Instrumentation (§23) | Generated `#zone`/`#count` are ordinary. `#zone` inside a macro body records into the compiler profile (`instr.ct`). (h) is an explicit wrapper, or the driver's `--instrument=functions` with a module filter (§7(h)). |
| Tests (§19) | Generated `test` declarations are ordinary tests located at the invocation. Their names come from strings, and E0004 applies at the invocation. |
| Backends, IR | Unchanged. Expansions are gone before lowering. Compile-time-only functions are lowered only into the compile-time IR module. |
| Debug info, traps | The line table maps generated code to locations by `macro.loc.rule`, which means invocation lines for generated text. For reading expansions, the informative driver command `w expand <prog>` prints each expansion with its location. |
| Bootstrap | Macros are `[later]`. w1's own sources may use them only once stage0 does, or once the project stops requiring stage0 to build w1 (design.md §13). See open question 1. |

---

## 3. Spec text (normative, ready to apply)

New areas for Appendix D: `code` (§24.1–24.3 code values, quotes, `std/ast`), `macro` (§24.4–24.7 invocation, splicing, hygiene, phasing, locations) and `lint` (§24.8 lints). Tags go into §6 as `decl.tag.*`, compile-time-only functions into §13 as `ct.only.*`, and type information into §13.7 as `ct.typeinfo.*`.

### 3.1 §2 lexical amendments

- [lex.src.stray] (amended) The printable ASCII character `\` cannot begin any token; outside comments and literals it is an error (E0105). (`@` is now a token, `lex.token.at`.)
- [lex.token.at] The token after `@` must be an identifier with no intervening whitespace; anything else (including a keyword) is an error (E0109 at the `@`).
- [lex.token.dollar] (amended) `$` immediately followed by `(` is the single token `$(` (an *unquote*, §24.2). Otherwise the token after `$` must be an identifier with no intervening whitespace; anything else is an error (E0108 at the `$`).
- [lex.directive.known] (amended) adds `#quote`, `#tag` and `#lint`, all [later].
- [lex.comment.doc] The **doc comment** of a module-scope constant declaration, field, enum member or union variant is the text of the maximal run of lines directly above its first token (above its `#tag` items, if any) that consist of optional spaces and tabs and a comment, with no other line between them and the item. Each line contributes the comment's text after `//` with one leading space removed, if present; the lines are joined with LF. A doc comment has no meaning; it is observable only through `ast.doc` (§24.3).

### 3.2 §3 grammar (see §4 of this document for the full productions)

- [syn.unquote.where] An `Unquote` may appear only inside a `Quote` (E0222 at the `$(`). [syn.unquote.list] An `Unquote` with `..` (a *list splice*) may appear only as an item of `ArgList`, `ElemList`, `ExprList`, `ParamList`, `ResultList`, `FieldList`, `MemberList`, `VariantList`, `StmtList`, `QuoteList`, or before the first `CaseClause` of a `SwitchStmt` (E0225 at the `..`). An `Unquote` without `..` may appear as an `Operand`, in place of the IDENT of a `Name` and in place of the STRING of a `Str`.
- [syn.quote.nest] A `Quote` inside a `Quote` is an error (E0223 at the inner `#quote`).
- [syn.tag.target] A `TagItem` must be followed, in its list, by an item that is not a `TagItem`. In a top-level or quote list that item must be a constant declaration; in a `FieldList`, `MemberList` or `VariantList` it must be a field, member or variant (E0224 at `#tag`).
- [stmt.expr.call] (amended) The only expressions permitted as a statement are a call, an `#insert` and a macro invocation (E0210). The results of a call, if any, are discarded, subject to §8.2. An `#insert` or invocation in statement position is spliced by `macro.splice.category`.

### 3.3 §6.6 Tags [later] (new)

- [decl.tag.form] `#tag e` applies to the item that follows it (`syn.tag.target`): a module-scope constant declaration, a field, an enum member or a union variant. Several tags may apply to one item; their order is kept.
- [decl.tag.value] `e` is evaluated at compile time like a constant initialiser (§13.1), as part of the unit of the item's declaration (for a field, member or variant: the unit of the declaration whose type expression contains it). Its type must be materialisable (§13.3) and not compile-time-only (`ct.only.types`) (E0912 at `e`).
- [decl.tag.inert] Tags do not affect the meaning of the program. They are observable only through `ast.type_tag`, `ast.field_tag`, `ast.member_tag`, `ast.variant_tag`, `lint.tag` and `lint.has_tag`, each of which yields the value of the first tag of the item whose value has the requested type.

### 3.4 §13 amendments

- [ct.only.types] The **compile-time-only types** are `type`, `code`, `lint.View`, and every struct, array, slice, pointer, optional or union type that has a field, element, target, payload or variant of a compile-time-only type. (`?type` remains an error, `type.opt.type`.) A struct, array or union type may have fields, elements or variants of compile-time-only types; it is then compile-time-only itself.
- [ct.only.fn] A function is **compile-time-only** if:
  - it is a type function;
  - any of its non-`$` parameters or results has a compile-time-only type (its *signature* is compile-time-only);
  - it is a `std/ast` or `std/lint` function;
  - or its body, outside compile-time positions (§13.1), calls a compile-time-only function or uses one as a function value.

  Compile-time-onlyness through calls is the least fixed point over the call graph, computed together with purity (§9.8).
- [ct.only.body] In a function whose signature is compile-time-only, and in a type function, variables, parameters (including non-`$` parameters of type `type`; `generic.param.type_needs_dollar` does not apply), fields, elements and results of compile-time-only types are permitted (`type.type.no_runtime` does not apply to them). A `type` value that is not comptime-known may be compared, stored, passed, quoted and given to the type builtins, but not used in a type position (E0486).
- [ct.only.runtime] A compile-time-only function cannot be needed at run time. It is an error (E0485 at the call or name) if `main`, a test body or an `#export` function calls a compile-time-only function, or uses one as a function value, outside a compile-time position. A materialised value (§13.3) containing such a function value is E0906. In other functions such a call makes the caller compile-time-only (`ct.only.fn`); it is not an error by itself.
- [ct.system.where] (amended) `#system` is permitted only lexically inside the operand of `#run` or inside a non-`code` argument of a macro invocation (E0910 at `#system`).
- [ct.introspect.v0] (unchanged) plus [ct.typeinfo] (replaces the [later] sketch):
  - [ct.typeinfo.def] `type_info(T) -> TypeInfo` describes T (§5.1 of this document gives `TypeInfo` and the accessors). Aggregates are described by counts; their parts are read with `field_info(T, i)`, `member_info(T, i)`, `variant_info(T, i)`, `param_info(T, i)` and `result_info(T, i)`, each `requires 0 <= i && i < count`. For a `distinct` type the result is `.distinct(base)`.
  - [ct.typeinfo.complete] These builtins need T's definition complete (and its layout, for `offset`). Needing them during the evaluation that T's completion depends on is E0907 (`ct.cycle`).
  - [ct.typeinfo.known] With comptime-known arguments the builtins are comptime-known (`ct.known.def`). In compile-time-only functions they also accept arguments that are not comptime-known.
  - `offset_of(T, "f")` is `field_info(T, i).offset` for the field named `f` (E0453 if none).
- [ct.insert.splice] (replaced by §24.4, `macro.insert.*`.)

### 3.5 §24 Code as data [later] (new)

#### 24.1 Code values

- [code.type.def] `code` is a predeclared type of the universe. Its values denote syntax trees, lists of syntax trees, or nothing (the **absent** code, its zero value). `code` is zeroable. It has no operators (E0446); `ast.equal` compares trees.
- [code.type.ct_only] `code` is compile-time-only (`ct.only.types`). Using a `code` value at run time is an error (E0485, located as for `type.type.no_runtime`). A `$` parameter of type `code` is E0813. A constant of type `code` is permitted.
- [code.value.immutable] Code values are immutable. Operations that build code return new values. Whether two values share storage is not observable.
- [code.value.text] A code value obtained from program text (a macro argument, `ast.decl_of`, a lint view) denotes that text's syntax as given by the mapping of §24.3.

#### 24.2 Quotes

- [code.quote.expr] `#quote(E)` evaluates to the code of the expression `E`.
- [code.quote.list] `#quote { L }` evaluates to a list whose items are the codes of the items of `L` in order. Items are statements, declarations (`pub` constants, tests, constants with tags) or case clauses. A `#tag` item is folded into the item it applies to.
- [code.quote.syntax] The quoted text is not checked. Only the operands of its unquotes are checked, as expressions of the enclosing function. Identifiers in a quote that are not produced by an unquote have *quote context* (`macro.hyg.context`).
- [code.quote.eval] Evaluating a quote evaluates its unquote operands once each, left to right in source order, and builds the tree.
- [code.quote.convert] An unquote `$(e)` is replaced by a code value determined by the type of `e` and its position, as in the table of §2.2 of the decision (to be copied into the spec). An operand of a type the table does not allow for the position is an error (E0924 at `e`). A code value of a category that the position does not accept, or a string that is not an identifier (`ast.is_name`) in a name position, traps (`requires`) when the quote is evaluated.
- [code.quote.splice] `$(..e)` requires `e` of type `[]code`, or a list `code`, and is replaced by its items. Each item must suit the list.

#### 24.3 The `std/ast` library

- [code.ast.normative] `std/ast` (§5.1 of this document) is part of the specification. Its `Node` union, its auxiliary types and the behaviour of its functions are normative. `ast.VERSION` is the version of the node set. Adding a construct to the grammar adds variants and increments it; existing variants keep their meaning. (Macros should give their `switch`es on `Node` an `else`.)
- [code.ast.map] The code of program text is given by the mapping from the productions of §3 to `Node` variants (the comments in §5.1). Parentheses are kept as `paren`. Automatic semicolons, the `results` parentheses of a one-result signature and the spelling of literals are not represented (`int_lit` holds the value, `float_lit` the digits without `_`, `string_lit` the decoded value, `char_lit` the rune).
- [code.ast.roundtrip] For every `Node` `n` with `ast.valid(n)`, `ast.node(ast.make(n))` equals `n`.
- [code.ast.pure] Every `std/ast` function is pure (`fn.contract.pure`) and compile-time-only. Allocation by `std/ast` functions (of nodes, lists and strings) is not allocation in the evaluation's heap and is not observable.
- [code.ast.valid] `ast.valid(n)` holds if and only if:
  - every child has the category the table of §5.1 requires (`absent` only where marked optional);
  - every `ident` name satisfies `ast.is_name` (an IDENT that is not a keyword or `_`, where `_` is allowed as the blank identifier in binding positions);
  - the shape restrictions of `syn.simple.shape`, `syn.cond.ident`, `syn.expr.elem_named` and `syn.results.all_or_none` hold.

  `ast.make` requires it.
- [code.ast.source] `ast.source(c)` is the program text of `c`, from the first byte of its first token to the last byte of its last token, if `c` is a code value of program text (`code.value.text`), and `none` otherwise.
- [code.ast.format] `ast.format(c)` is the **canonical text** of `c`, one line: the tokens of `c`, in grammar order, each spelled canonically, separated by one space, except:
  - there is no space after `(` `[` `.{` `.` `.*` `$` `$(` `@`, a prefix operator or a type prefix (`*` `?` `[]` `[N]`), the `..` of a spread or list splice, or the `#` directive tokens' operand-less forms;
  - there is no space before `(` of a call, `[` of an index or slice, `)` `]` `,` `;` `.` `.*` `.{` and the `:` of a field, parameter, result, case or label;
  - a block or body is `{ S1; S2 }`, an empty one `{}`; a list literal is `.{a, b}`;
  - integers are decimal, floats as stored, characters and strings as in `type.name.ct_value`; a `type_ref` is written as its canonical type name and a `value` node as `type.name.ct_value`;
  - a `binary` whose operand has lower precedence (or, on the right, equal precedence) than the operator, and a `unary` whose operand is a `binary`, have that operand written in parentheses when it is not a `paren` node.

  For codes without `type_ref` and `value` nodes, `ast.parse_expr`/`ast.parse_list` of the canonical text gives an equal tree.
- [code.ast.parse] `ast.parse_expr(s)` and `ast.parse_list(s)` parse `s` as an `Expr`, resp. a `QuoteList`, under §2–§3 (a file that consists of `s`). On failure they return `ast.SyntaxError` with `ParseDetail.{offset, message}`; this is not a compile error. The identifiers of the result have use-site context.
- [code.ast.positions] No `std/ast` function reveals a source position. `ast.with_pos(c, like)` returns `c` with `like`'s position (`macro.loc.rule`).
- [code.ast.decl_of] `ast.decl_of(T)` is the code of the constant declaration whose initialiser created the nominal type T (`generic.typefn.created`: for a type created by a type-function instantiation, the type function's declaration), or absent for other types.

#### 24.4 Splicing and invocations

- [macro.insert.operand] `#insert e` evaluates `e` at compile time as one evaluation (§13.5; E0901–E0903 at `e`). `e` must have type `code` (E0911 at `e`), or be a call of a function whose results are `(code, Error(D))`.
- [macro.call.callee] In a macro invocation `@P(args)`, `P` must denote a module-scope function whose results are `code` or `(code, Error(D))` (E0920 at the last name of `P`).
- [macro.call.args] Arguments correspond to parameters as in a call (§7.6; E0460, E0461; a spread is E0481). For a parameter of type `code`, the argument is not checked or evaluated: the parameter receives the argument's code (`code.value.text`). For a variadic parameter `..code`, the parameter receives the codes of the remaining arguments, in order. Every other argument is checked with the parameter's type as its expected type (for `$` parameters, by §12.2) and evaluated at compile time; it must be comptime-known (E0486) unless it is or contains `#system` (`ct.system.where`).
- [macro.call.meaning] The invocation is one compile-time evaluation of the call of `P` with those arguments (E0901–E0903 at the invocation's `@`). Its result is spliced by `macro.splice.*`.
- [macro.fail.report] If the call's error result is not `ok`, the expansion fails: E0921, located by `macro.loc.rule` at the detail's `at` when the detail type is `ast.Failure` and `at` is present, otherwise at the invocation. Nothing is spliced.
- [macro.splice.category] The result, or the value of an `#insert` operand, must suit the position (E0922 at the invocation):
  - In an `Operand` position (including type positions) it must be an expression.
  - In statement position (the entire expression of an expression statement) it may be absent (nothing is spliced), an expression (an expression statement, `stmt.expr.call` applies), a statement, or a list of statements and local constant declarations. A list's items replace the statement in its statement list, in order; no scope is opened.
  - At module scope (`InsertDecl`, or a `MacroCall` item) it may be absent, a declaration (`const_decl`, `test_decl`, `insert`, `macro_call`), or a list of declarations.
- [macro.splice.check] The spliced code is checked as if it were written in place of the invocation, with the identifiers resolved by §24.5. The restrictions of §3 that `ast.valid` does not cover apply to it, with their codes, located by `macro.loc.rule`.
- [macro.splice.once] Each invocation and `#insert` is expanded as if exactly once per build, and once per instantiation when it occurs in the body of a generic function or type function (`ct.once`). Expansions are isolated and deterministic (`ct.isolated`, `ct.deterministic`); the meaning of a program does not depend on the order in which they are performed.
- [macro.splice.nested] A spliced result may contain further invocations and `#insert`s; they are expanded in turn. Their nesting is bounded (`limit.macro.depth`, E0990 at the invocation that exceeds it); so is the number of nodes in one result (`limit.macro.nodes`, E0991 at the invocation).

#### 24.5 Hygiene

- [macro.hyg.context] Every identifier in a code value has a context:
  - *use-site*: identifiers of program text, and identifiers made by `ast.ident`, by an unquote of a `string` in a name position, or by `ast.parse_*`;
  - *quote context (M)*: identifiers written in a `#quote` in module M;
  - *fresh*: identifiers made by `ast.fresh`, each call a new context.
- [macro.hyg.mark] When an expansion's result is spliced, every quote-context identifier in it that has no mark receives the mark of this expansion. Identifiers that already have a mark keep it. Identifiers with use-site or fresh context are unchanged.
- [macro.hyg.resolve] Name resolution (§6) in spliced code:
  - A use-site identifier resolves as an identifier written at the invocation, in its scopes (including bindings made by other use-site identifiers of the expansion).
  - An identifier with quote context (M, k) resolves to a binding made in spliced code by an identifier with the same name and the same (M, k) whose scope contains it. Failing that, it resolves in the module scope of M, then the universe (E0301 if neither has it).
  - A fresh identifier resolves only to a binding made by an identifier with the same fresh context (E0301 otherwise).
- [macro.hyg.nested] An identifier made by `ast.ident` or `ast.parse_*` while evaluating an invocation that is itself in spliced code takes the context and mark of that invocation's callee name, instead of the use-site context of the outermost invocation.
- [macro.hyg.unique] The uniqueness rules `decl.shadow.local`, `decl.unique.module` and `decl.scope.labels` compare identifiers that have the same name and the same context and mark; identifiers of different contexts never conflict.
- [macro.hyg.access] Visibility (`mod.vis.*`) of a declaration named by an identifier, and of a field, member or variant named by a selection or literal element, is checked from the module of the name's context: M for quote context, the invoking module for use-site and fresh context. E0315 for a composite literal is checked from the module in which the literal's node was written (M for nodes of a quote, otherwise the invoking module).
- [macro.hyg.hidden] A module-scope declaration whose name has quote or fresh context is a **hidden declaration** of the invoking module: only identifiers with the same context and mark can refer to it. It may not be `pub` (E0923 at the invocation). Its canonical name and display name (`type.name.canonical`, `fn.name.display`) use `NAME@K`, where K numbers, from 1, the expansions of the module that declare hidden declarations, in the order of their locations (`macro.loc.rule`; ties in nesting pre-order).

#### 24.6 Phasing

- [macro.phase.module] Every module-scope invocation and `InsertDecl` is a unit (§0.4) of the declaration phase. Each declaration it splices is a unit too; for ordering (`decl.unique.module`, `diag.format.order`, `test.run.select`, `ct.cycle.report`) it is located at the invocation, and the declarations of one expansion follow their order in the result.
- [macro.phase.lookup] A lookup of a name in the module scope of module M (an unqualified name that no block scope declares, or a selection `m.X` of M) that finds neither a declaration of M nor a universe name, while M has module-scope invocations that are not yet expanded, is decided only after they have been expanded. Then E0301 (resp. E0312) applies.
- [macro.phase.body] An invocation in a function body, test body or constant initialiser is expanded when checking reaches it (`diag.report.per_unit` order), and its result is checked at that point.
- [macro.phase.cycle] If an expansion needs, for evaluating its call (the callee's body, its non-code arguments, `type_info`, `ast.decl_of`, tag queries), a declaration, type or name that can be produced or completed only after that expansion, the program is in error (E0907, reported by `ct.cycle.report`, at the first invocation of the cycle).

#### 24.7 Locations in generated code

- [macro.loc.direct] A source position is *direct* if it lies in program text outside every `Quote`.
- [macro.loc.rule] The **location** of a construct of spliced code is the position of its first token if that position is direct. Such positions come from program text (macro arguments, `ast.decl_of`) and from `ast.with_pos` with a node that has a direct position. Otherwise the location is the location of the invocation (`@` or `#insert`) whose expansion contains the construct, applying this rule to that invocation if it is itself spliced. This location is the primary location (`diag.loc.primary`) of every diagnostic about the construct, and its trap location (§17.3).
- [macro.loc.human] *Note:* human-readable diagnostics should show the chain of invocations and the position in the quote that wrote the construct.
- [trap.report.condition] (amended) For a condition whose first token's position is not direct, the source text is `ast.format` of the condition.

#### 24.8 Lints

- [lint.enable] `#lint e` at module scope requires `e` to be a comptime-known value of type `lint.Lint` (E0450, E0486 at `e`). It enables that lint for the module containing the item. A module runs each distinct enabled `Lint` value once.
- [lint.when] If and only if no error was reported for the program and `--lint` is not `off`, the implementation performs a **lint run** for every pair of a module and a lint enabled in it. A lint run is one compile-time evaluation of `l.run(view, alloc, sink)`. `view` gives read access to the checked program (`std/lint`, §5.3), `alloc` allocates in the evaluation's private heap, and `sink` is a `diag.Sink` provided by the implementation. Lint runs are isolated (`ct.isolated`). A trap or exceeded limit is E0901–E0903 at the `#lint` operand.
- [lint.report] Each call of the sink's `report` with error `err`, location `loc` and message `msg` produces one **lint diagnostic** at `loc` whose name is `error_name(err)`. `err` must not be `ok` (a `requires` trap otherwise).
- [lint.severity] A lint diagnostic is a **warning** unless the lint value has `deny` set or `--lint=deny` is given; then it is an error.
- [lint.no_effect] Lint runs do not change the program: apart from the diagnostics, compiling with lints on or off produces the same program.

#### 24.9 §0.4, §0.5, §17, §20, §21, §23 amendments

- [diag.code.one] (amended) Each error reported is exactly one code from Appendix C or one lint name (`lint.report`).
- [diag.lint.format] With `--diag-format=codes`, a lint diagnostic (warning or error) is written as one line `PATH:LINE:COL: NAME`, where NAME is its name (e.g. `tools/lints.Allocates`), and is sorted and deduplicated together with the other lines (`diag.format.order`).
- [diag.lint.status] Warnings do not change the exit status and do not prevent program output; lint errors are errors for `diag.report.status`. `diag.report.per_unit` does not limit lint diagnostics.
- [limit.macro.depth] (table row) nesting of expansions within one expansion chain: minimum 64; E0990 at the invocation that exceeds it.
- [limit.macro.nodes] (table row) nodes in the result of one expansion: minimum 2²⁰; E0991 at the invocation.
- [trap.loc.generated] For constructs of spliced code, the locations of `trap.loc.rules` are taken by `macro.loc.rule`; so is the `called from` location.
- [build.driver.flags] (amended) adds `--lint=on|off|deny` (on `check`, `build`, `run`, `test`; default `on`).
- [v0.later.syntactic] (amended) adds macro invocations, `#quote`, unquotes, `#tag` and `#lint` to the syntactically recognised [later] constructs (E0001 at each occurrence).
- [instr.compiler.profile] (amended) adds one zone per expansion, named `expand` + the callee's display name + the invocation's location, and one zone per lint run (`lint` + the `Lint` constant's canonical name + the module path). [later] `--profile-compiler-summary=PATH` writes the deterministic lines `expand NAME COUNT NODES` and `lint NAME MODULE REPORTS`, sorted byte-wise.

### 3.6 Appendix C — new and amended codes

| Code | Condition | Primary location | Rule |
|---|---|---|---|
| E0109 | `@` not immediately followed by an identifier | the `@` | `lex.token.at` |
| E0210 | (amended) expression statement that is not a call, `#insert` or invocation | the first expression | `stmt.expr.call` |
| E0222 | `$(` outside a `#quote` | the `$(` | `syn.unquote.where` |
| E0223 | `#quote` inside a `#quote` | the inner `#quote` | `syn.quote.nest` |
| E0224 | `#tag` not followed by an item it can apply to | the `#tag` | `syn.tag.target` |
| E0225 | list splice `$(..e)` outside a list position | the `..` | `syn.unquote.list` |
| E0485 | (amended) also: a `code` value or compile-time-only function at run time | as before; for a call, the call | `type.type.no_runtime`, `code.type.ct_only`, `ct.only.runtime` |
| E0911 | (amended) `#insert` operand not of type `code` | the operand | `macro.insert.operand` |
| E0912 | tag value of a type that cannot be a tag | the tag expression | `decl.tag.value` |
| E0920 | invocation callee not a module-scope function returning `code` or `(code, Error(D))` | the callee's last name | `macro.call.callee` |
| E0921 | macro returned an error (expansion failed) | `macro.fail.report` | `macro.fail.report` |
| E0922 | expansion result does not suit its position | the invocation | `macro.splice.category` |
| E0923 | `pub` hidden declaration | the invocation | `macro.hyg.hidden` |
| E0924 | unquote operand of a type not allowed in its position | the operand | `code.quote.convert` |
| E0990 | expansion nesting limit exceeded | the invocation | `limit.macro.depth` |
| E0991 | expansion size limit exceeded | the invocation | `limit.macro.nodes` |

All are free in today's Appendix C. E0911 keeps its rule and changes only its operand type. It was [later] and never implemented, so no conformance test depends on it. E0424 stays, but `ct.only.body` exempts compile-time-only signatures from it.

---

## 4. Grammar changes

```
TopDecl     = [ "pub" ] Name ConstRest
            | TestDecl
            | InsertDecl
            | MacroCall                                  [later] (§24.4)
            | TagItem                                    [later] (§6.6)
            | LintDecl .                                 [later] (§24.8)
InsertDecl  = "#insert" Expr .                           [later]
TagItem     = "#tag" Expr .                              [later]
LintDecl    = "#lint" Expr .                             [later]
TestDecl    = "test" Str [ "(" [ Param ] ")" ] Block .

Stmt        = … as today, without InsertStmt …          (#insert is now an Operand)
AssertStmt  = ( "assert" | "audit" ) "(" Expr [ "," Str { "," Expr } ] [ "," ] ")" .
ForHead     = [ "&" ] Name [ "," Name ] "in" Expr [ ".." Expr ] .
BreakStmt   = "break" [ Name ] .        ContinueStmt = "continue" [ Name ] .
SwitchStmt  = "switch" Expr "{" { Unquote [ ";" ] } { CaseClause } "}" .

Operand    += MacroCall                                  [later]
            | "#insert" Unary                            [later]
            | Quote                                      [later]
            | Unquote .                                  [later] (only inside a Quote)
MacroCall   = "@" IDENT { "." IDENT } "(" [ ArgList ] ")" .
Quote       = "#quote" ( "(" Expr ")" | "{" QuoteList "}" ) .
QuoteList   = [ QuoteItem ] { ";" [ QuoteItem ] } .
QuoteItem   = Stmt | "pub" Name ConstRest | TestDecl | TagItem | CaseClause .
Unquote     = "$(" [ ".." ] Expr ")" .
Name        = IDENT | Unquote .
Str         = STRING | Unquote .

PlainSuffix = … | "." Name | … .          Operand: "." Name (implicit selector)
Param       = [ "$" ] Name ":" [ ".." ] TypeExpr | Unquote .     (an Unquote item must have "..")
FieldList   = [ FieldItem ] { ";" [ FieldItem ] } .   FieldItem   = Field | TagItem .
Field       = [ "pub" ] Name ":" TypeExpr | Unquote .
Member      = Name [ "=" Expr ] .   MemberList  items: Member | TagItem
Variant     = Name [ ":" TypeExpr ] . VariantList items: Variant | TagItem
```

**LL(1) confirmation** (new Appendix B items):

13. **Macro calls.** `@` is a distinct token and starts only `MacroCall`. Its path is `IDENT {"." IDENT}`, followed by a mandatory `(`, and it is decided token by token.
14. **Quotes.** `#quote` is followed by `(`, which selects an expression, or `{`, which selects a `QuoteList`. In a `QuoteList`, `pub`, `test`, `#tag`, `case` and `else` cannot start a `Stmt`, so items are decided by their first token. A `CaseClause`'s statements end at `case`, `else` or `}`, as today.
15. **Unquotes.** `$(` is one token, distinct from `$`. Right after it, `..` selects a list splice. In `Param`, `Field`, `Member` and `Variant` an item starting with `$(` is a list splice if `..` follows. Otherwise it is a name, and the production continues with `:` or `=` as for IDENT. This is a left factoring of `$(`, not an extra token of lookahead. In statement position `$(n) :: e` and `$(l): while …` are parsed by the existing `SimpleStmt` cover grammar, with the shape check accepting an `Unquote` wherever it accepts an IDENT.
16. **`#insert`** moved from statement starter to `Operand`. FIRST(Stmt) and FIRST(Expr) stay disjoint except through `SimpleStmt`. `#tag` and `#lint` start only list items.
17. The FIRST set of `Operand` gains `@ #insert #quote $(`, which are disjoint from the existing sets. No new statement starter is in FIRST(Expr).

No symbol table is needed: whether an argument is quoted is decided by the checker from the callee's parameter types, never by the parser. `SwitchStmt`'s leading list splices come before the first `case`, so `case` after an unquote item is never ambiguous. Semicolons: lines ending in `)` (invocations, unquotes) or `}` (quotes) already end statements.

---

## 5. Libraries

### 5.1 `std/ast` (normative outline)

```
// std/ast — code as data (spec §24). Every function is pure and compile-time-only.
pub VERSION :: 1

pub UnOp     :: enum { neg; not; bit_not; addr }                                   // - ! ~ &
pub BinOp    :: enum { or; and; eq; ne; lt; le; gt; ge; add; sub; add_wrap; sub_wrap; bit_or; bit_xor;
                       mul; div; rem; mul_wrap; shl; shr; bit_and }
pub AssignOp :: enum { add; sub; mul; div; rem; add_wrap; sub_wrap; mul_wrap; bit_and; bit_or; bit_xor; shl; shr }
pub Category :: enum { absent; list; expr; stmt; decl; part }     // const_decl is decl (also valid as a statement)

pub Node :: union {
    absent
    list:          int                 // number of items; ast.at(c, i)
    // leaves (expr)
    ident:         string              // IDENT (context not observable)
    int_lit:       u64                 // INT
    float_lit:     string              // FLOAT, digits without '_'
    char_lit:      rune                // CHAR
    string_lit:    string              // STRING or raw string, decoded
    true_lit; false_lit; none_lit
    value:         Value               // typed compile-time value (ast.value, $( ))
    type_ref:      type                // a type, denoted directly
    // expressions (expr)
    paren:         code                // ( e )
    implicit_sel:  code                // . Name                      (ident)
    composite:     Composite           // [T] .{ elems }
    field_init:    FieldInit           // Name = e                    (part; composite elements only)
    dollar:        code                // $ IDENT in a parameter type (ident)
    unary:         Unary               // PrefixOp Unary
    binary:        Binary
    call:          Call                // callee ( args )
    spread:        code                // .. e                        (part; last call argument)
    index:         Index               // base [ i ]
    slice:         Slice               // base [ lo .. hi ]           (lo, hi optional)
    select:        Select              // base . Name
    deref:         code                // base .*
    fn_expr:       Fn                  // fn … (body absent: a function type)
    ptr_type:      code                // * T
    opt_type:      code                // ? T
    slice_type:    code                // [] T
    array_type:    ArrayType           // [N] T, [_] T (len absent)
    struct_type:   code                // struct { fields }           (list of field)
    enum_type:     EnumType
    union_type:    code                // union { variants }          (list of variant)
    distinct_type: code
    import_expr:   string
    error_expr:    string
    run:           code                // #run e
    system                             // #system                     [later]
    foreign:       Foreign             // #foreign "sym" T
    export_expr:   Foreign             // #export "sym" fn            [later]
    insert:        code                // #insert e                   (expr, stmt or decl position)
    macro_call:    MacroCall           // @a.b(args)
    // statements (stmt)
    block:         code                // { stmts }
    if_stmt:       If
    while_stmt:    While
    for_stmt:      For
    switch_stmt:   Switch
    return_stmt:   code                // list of values
    break_stmt:    code                // label ident or absent
    continue_stmt: code
    labeled:       Labeled             // Name : loop
    defer_stmt:    code
    unsafe_block:  code                // block
    unchecked:     code                // #unchecked block            [later]
    parallel_stmt: Parallel            //                             [later]
    assert_stmt:   Assert
    zone_stmt:     Zone
    count_stmt:    Count
    expr_stmt:     code
    define:        Assign              // left := right   (lists)
    assign:        Assign              // left = right
    op_assign:     OpAssign
    var_decl:      VarDecl             // Name : T [= e]
    // declarations (decl)
    const_decl:    ConstDecl           // [pub] Name [: T] :: e  /  Name : T : e   (module or block scope)
    test_decl:     TestDecl
    // parts (part)
    case_clause:   Case
    param:         Param
    result:        Result
    contract:      Contract
    field:         Field
    member:        Member
    variant:       Variant
}

pub Value     :: struct { pub type: type; pub text: string }        // text: type.name.ct_value
pub Composite :: struct { pub type: code; pub elems: code }         // type optional
pub FieldInit :: struct { pub name: code; pub value: code }
pub Unary     :: struct { pub op: UnOp; pub operand: code }
pub Binary    :: struct { pub op: BinOp; pub left: code; pub right: code }
pub Call      :: struct { pub callee: code; pub args: code }
pub Index     :: struct { pub base: code; pub index: code }
pub Slice     :: struct { pub base: code; pub low: code; pub high: code }
pub Select    :: struct { pub base: code; pub name: code }
pub Fn        :: struct { pub is_unsafe: bool; pub params: code; pub results: code
                          pub contracts: code; pub body: code }      // results: list of result
pub ArrayType :: struct { pub len: code; pub elem: code }
pub EnumType  :: struct { pub backing: code; pub members: code }
pub Foreign   :: struct { pub symbol: string; pub type: code }
pub MacroCall :: struct { pub path: code; pub args: code }          // path: list of ident
pub If        :: struct { pub bind: code; pub cond: code; pub then: code; pub els: code }  // bind: `if x := e`
pub While     :: struct { pub bind: code; pub cond: code; pub body: code }
pub For       :: struct { pub by_ref: bool; pub first: code; pub second: code
                          pub seq: code; pub end: code; pub body: code }
pub Switch    :: struct { pub operand: code; pub cases: code }
pub Case      :: struct { pub is_else: bool; pub values: code; pub body: code }  // body: list of statements
pub Labeled   :: struct { pub label: code; pub loop: code }
pub Assert    :: struct { pub is_audit: bool; pub cond: code; pub message: code; pub args: code }
pub Zone      :: struct { pub name: code; pub body: code }
pub Count     :: struct { pub name: code; pub amount: code }
pub Assign    :: struct { pub left: code; pub right: code }
pub OpAssign  :: struct { pub op: AssignOp; pub place: code; pub value: code }
pub VarDecl   :: struct { pub name: code; pub type: code; pub init: code }
pub ConstDecl :: struct { pub is_pub: bool; pub tags: code; pub name: code; pub type: code; pub value: code }
pub TestDecl  :: struct { pub name: string; pub param: code; pub body: code }
pub Param     :: struct { pub is_ct: bool; pub variadic: bool; pub name: code; pub type: code }
pub Result    :: struct { pub name: code; pub type: code }
pub Contract  :: struct { pub is_ensures: bool; pub is_audit: bool; pub expr: code }
pub Field     :: struct { pub is_pub: bool; pub tags: code; pub name: code; pub type: code }
pub Member    :: struct { pub tags: code; pub name: code; pub value: code }
pub Variant   :: struct { pub tags: code; pub name: code; pub payload: code }
pub Parallel  :: struct { … }                                       // [later], mirrors §3.2

// inspection and construction
pub node      :: fn(c: code) -> Node
pub make      :: fn(n: Node) -> code                 requires valid(n)
pub valid     :: fn(n: Node) -> bool
pub category  :: fn(c: code) -> Category
pub present   :: fn(c: code) -> bool                 // c is not absent
pub absent    :: fn() -> code
pub equal     :: fn(a: code, b: code) -> bool        // structure and names; not contexts, not positions
pub children  :: fn(c: code) -> code                 // list of every non-absent child, in source order
// lists
pub len       :: fn(l: code) -> int                  requires category(l) == .list
pub at        :: fn(l: code, i: int) -> code         requires category(l) == .list && 0 <= i && i < len(l)
pub list      :: fn(items: ..code) -> code
pub push      :: fn(l: code, x: code) -> code        requires category(l) == .list
pub concat    :: fn(a: code, b: code) -> code        // a list item is flattened one level
// names
pub is_name   :: fn(s: string) -> bool
pub ident     :: fn(name: string) -> code            requires is_name(name)      // use-site context
pub fresh     :: fn(base: string) -> code            requires is_name(base)      // fresh context
pub name      :: fn(c: code) -> string               requires category(c) == .expr   // of an ident
// values and literals
pub value     :: fn(v: $T) -> code                   // materialisable T, or type (type_ref); string → string_lit
pub int_lit   :: fn(v: u64) -> code
pub float_lit :: fn(digits: string) -> code          requires …   // valid FLOAT spelling
pub char_lit  :: fn(r: rune) -> code
pub string_lit :: fn(s: string) -> code
// text
pub source    :: fn(c: code) -> ?string
pub format    :: fn(c: code) -> string
pub text      :: fn(c: code) -> string               // source(c) if present, else format(c)
pub join      :: fn(parts: ..any) -> string          // each part as fmt.write_any formats it
pub doc       :: fn(c: code) -> ?string              // lex.comment.doc of a declaration/field/member/variant
pub SyntaxError :: error "syntax error"
pub ParseDetail :: struct { pub offset: int; pub message: string }
pub parse_expr :: fn(s: string) -> (code, Error(ParseDetail))
pub parse_list :: fn(s: string) -> (code, Error(ParseDetail))
// positions and failures
pub with_pos  :: fn(c: code, like: code) -> code
pub Failure   :: struct { pub at: code; pub note: string }
// reflection that macros may use (recorded as expansion inputs)
// (non-$ `type` parameters: these are compile-time-only, ct.only.body)
pub decl_of     :: fn(t: type) -> code
pub type_tag    :: fn(t: type, $Tag: type) -> ?Tag
pub field_tag   :: fn(t: type, i: int, $Tag: type) -> ?Tag
pub member_tag  :: fn(t: type, i: int, $Tag: type) -> ?Tag
pub variant_tag :: fn(t: type, i: int, $Tag: type) -> ?Tag
```

Categories for `valid`: expression children (`paren`, `unary.operand`, `binary.*`, `call.callee`, `index.*`, `select.base`, …) must be `expr`. `call.args` is a list of `expr` or (last) `spread`. `block` and `case.body` are lists of `stmt` or `decl` (`const_decl` only). `fn_expr.params` and `.results` are lists of `param` and `result`. `struct_type` takes fields, `enum_type.members` takes members, and `union_type` takes variants. All names are `ident`. `Composite.type`, `Slice.low`/`.high`, `If.bind`/`.els`, `For.second`/`.end`, `Fn.body`, `VarDecl.type`/`.init`, `ConstDecl.type`, `Result.name`, `Member.value` and `Variant.payload` may be absent. A `list` used where a single child is expected is invalid.

### 5.2 Universe additions (Appendix A)

```
code                                                         // type, §24.1
TypeInfo :: union {
    boolean; rune; string; error_value; any_value; raw_pointer; type_value; code_value
    integer:     IntInfo             // .{ signed: bool, bits: int }
    float:       int                 // 32 or 64
    array:       ArrayInfo           // .{ len: int, elem: type }
    slice:       type
    pointer:     type
    optional:    type
    record:      int                 // number of fields
    enumeration: EnumInfo            // .{ backing: type, members: int }
    tagged:      int                 // number of variants
    function:    FnInfo              // .{ params: int, results: int, detail: type, is_unsafe: bool, variadic: bool }
    distinct:    type                // base
}
FieldInfo   :: struct { name: string; type: type; offset: int; is_pub: bool }
MemberInfo  :: struct { name: string; pattern: u64 }        // value, zero/sign-extended per backing type
VariantInfo :: struct { name: string; has_payload: bool; payload: type }   // payload = NoDetail if none
type_info(T) field_info(T, i) member_info(T, i) variant_info(T, i) param_info(T, i) -> type
result_info(T, i) -> type   offset_of(T, "f") -> int
```

### 5.3 `std/lint` (normative outline)

```
// std/lint — compile-time lints (spec §24.8). Every function is pure and compile-time-only.
ast  :: import "std/ast"
diag :: import "std/diag"

pub Lint :: struct {
    pub run:  fn(v: *View, a: *Allocator, d: *diag.Sink)
    pub deny: bool                                   // reports are errors
}
pub deny     :: fn(l: Lint) -> Lint                  // l with deny = true
pub View     :: struct { … }                         // internal; compile-time-only (holds code)

pub module    :: fn(v: *View) -> string              // canonical path of the linted module
pub decls     :: fn(v: *View) -> code                // the module's items (const_decl, test_decl, macro_call,
                                                     // insert) in (display path, position) order
pub expansion :: fn(v: *View, inv: code) -> code     // the spliced result of an invocation or #insert
pub type_of   :: fn(v: *View, e: code) -> (type, bool)     // checked type of an expression (false: not available)
pub denoted   :: fn(v: *View, t: code) -> (type, bool)     // the type a type expression denotes
pub Target    :: union { none; local: code; param: code; decl: code; builtin: string; module: string }
pub target    :: fn(v: *View, e: code) -> Target           // what an ident / selection / callee denotes
pub callee    :: fn(v: *View, call: code) -> code          // const_decl of a directly called function, else absent
pub is_builtin_call :: fn(v: *View, call: code) -> bool
pub module_of :: fn(v: *View, d: code) -> string
pub tag       :: fn(v: *View, d: code, $T: type) -> ?T
pub has_tag   :: fn(v: *View, d: code, $T: type) -> bool
pub is_pure   :: fn(v: *View, d: code) -> bool         // §9.8, for a function declaration
pub loc       :: fn(v: *View, c: code) -> diag.Loc     // macro.loc.rule, display path
```

Every query about a declaration or node of another module is recorded as an input of the lint run (§6.3).

---

## 6. Compile pipeline and cost model

### 6.1 Cost when unused: zero by construction

| Mechanism | What runs in a program that does not use it |
|---|---|
| lexer, parser | three more `switch` cases (`@`, `$(`, new directives); per-module flags set only when one occurs |
| module-scope invocations | nothing. A lookup miss tests the flag `has_pending_expansions`, and misses happen only on the way to E0301/E0312 (universe hits are checked first) |
| body invocations | nothing; they are found by the checker's normal node dispatch |
| hygiene | real files have no context side-table; resolution takes the hygienic path only for nodes of synthetic files (one branch on the file kind) |
| code views of program text | created only when a macro argument, `decl_of` or a lint asks; they are (file, node) pairs over the existing flat AST, with no copy |
| doc comments | computed from source bytes on demand |
| tags | evaluated only where `#tag` occurs |
| compile-time-only fixpoint | one extra bit on the purity pass's existing call edges |
| lints | no `#lint` (or `--lint=off`) means no phase, no view, no interpreter |
| compile-time IR module | still created only on the first compile-time evaluation (as today) |

### 6.2 Cost model when used

Numbers below use w1 on a Raspberry Pi 5: the interpreter runs 75–120 M IR instructions per second, and the checker about 0.5–1 M lines per second.

- **An expansion** costs:
  - the macro's evaluation: its steps, about 10 ns each;
  - building the result: about 30 bytes and a few ns per node in the code store;
  - the splice: an O(nodes) copy into the module's synthetic flat AST, with side arrays for (position, direct flag, context, mark, origin module);
  - checking the result, which costs the same as the equivalent hand-written code.

  Typical costs:
  - `@check.eq`: about 300 steps and 25 nodes, around 5 µs;
  - `@json.derive` of a 10-field struct: about 10⁴ steps and 400 nodes, around 0.2 ms;
  - a 1 000-invocation project: tens of milliseconds.
- **A lint run** walks the module's nodes. At about 50 interpreted instructions per visited node, a 10 000-line module (about 150 k nodes) takes about 0.1 s. That is why lint runs are cached per module and run in parallel. Later, compile-time code can be JIT-compiled through the native backend (design.md §12.2), and all of it gets faster.
- **Waiting lookups** cost only a re-check of the waiting job when the module's expansions finish.

### 6.3 Caching keys

| Entity | Key | Notes |
|---|---|---|
| expansion | H(callee's compile-time IR closure, the argument codes' structure and names (not positions, contexts or marks), the canonical forms of the non-code argument values, the recorded queries with result hashes: `type_info`/accessors, `decl_of`, tags, `doc`, `#system` file reads) | Positions and marks are unobservable (`code.ast.positions`), so the key does not change when unrelated lines move. The cached result is stored with argument references (argument i, path), which are rebound to the current arguments, and so to their positions, on reuse. |
| lint run | H(lint function's IR closure, the module's content hash (sources plus expansion results), the recorded reads of other modules' declarations, types and annotations, the `--lint` mode) | Per-module invalidation that stays correct across modules, without a facts protocol. |
| `#run` | unchanged (`[later]` cross-build cache) | Expansions and lints share its store. |

Within one build, identical keys are memoised, which covers generic instantiations of syntax-only invocations. A cache across builds is `[later]`, together with `#run`'s.

### 6.4 Parallelism

- Body expansions run in the body's job, on that worker's interpreter. The code store is append-only per worker, and handles carry the worker id, so there is no global lock.
- Module-scope expansions are jobs on the queue. A waiting lookup suspends its job, as the existing suspension does. In w1's current abort-and-rerun model the lookup aborts the unit and re-runs it after the expansions; that is correct because jobs are idempotent.
- Lint runs are independent jobs. They can overlap with lowering and code generation. When a denied lint reports, the output is discarded and the exit status is 1.

### 6.5 Instrumentation story

- `--profile-compiler=trace.json` (§23.8) includes:
  - zones `expand <macro> <path:line:col>` and `lint <lint> <module>`;
  - counters `macro.nodes`, `macro.memo_hits`, `lint.reports`;
  - every `#zone`/`#count` executed inside macros and lints (`instr.ct`). A macro author profiles a slow macro exactly as they would profile a program.
- `--profile-compiler-summary=PATH` gives deterministic counts (`expand NAME COUNT NODES`, `lint NAME MODULE REPORTS`). Diffing it in CI catches a macro that suddenly runs 10× more often.
- `w expand <prog>` (informative) prints every expansion in canonical form with its location. Code review and debugging see exactly what was generated.

---

## 7. Examples

### (a) Derive a JSON encoder and decoder

```
// user module
json :: import "std/json"

Point :: struct {
    x: f64
    y: f64
    #tag json.name("label")
    title: string
}

@json.derive(Point, write_point, read_point)

main :: fn(sys: *System) -> int {
    p := Point.{ x = 1, y = 2, title = "origin" }
    if write_point(sys.stdout, p) != ok { return 1 }
    return 0
}
```

```
// std/json/derive.w   (module std/json; it imports std/io and std/str)
ast :: import "std/ast"

pub Name :: struct { pub name: string }
pub name :: fn(s: string) -> Name { return .{ name = s } }
pub NotStruct :: error "json.derive needs a struct type"

// @json.derive(T, encode, decode) declares, in the invoking module:
//   encode :: fn(w: *io.Writer, v: T) -> Error
//   decode :: fn(p: *Parser, v: *T) -> Error
pub derive :: fn($T: type, encode: code, decode: code) -> (code, Error(ast.Failure)) {
    n := 0
    if r := type_info(T).record { n = r } else {
        return _, NotStruct, .{ note = type_name(T) }        // at absent: reported at the invocation
    }
    enc := ast.list()
    for i in 0..n {
        f := field_info(T, i)                                // FieldInfo holds a type: allowed, derive is compile-time-only
        sep := ","
        if i == 0 { sep = "" }
        enc = ast.concat(enc, #quote {
            err = io.write_str(w, $(ast.join(sep, "\"", key_of(T, i), "\":")))
            if err != ok { return err }
            err = write_value(w, v.$(f.name))                // generic over the field type (std/json internal)
            if err != ok { return err }
        })
    }
    dec := #quote { err = skip_value(p) }                    // the if/else chain, built from the last field
    j := n - 1
    while j >= 0 {
        dec = #quote {
            if k == $(key_of(T, j)) { err = read_value(p, &v.$(field_info(T, j).name)) } else { $(..dec) }
        }
        j -= 1
    }
    return #quote {
        $(encode) :: fn(w: *io.Writer, v: $(T)) -> Error {
            err := io.write_str(w, "{")
            if err != ok { return err }
            $(..enc)
            return io.write_str(w, "}")
        }
        $(decode) :: fn(p: *Parser, v: *$(T)) -> Error {
            err := object_begin(p)
            while err == ok && more(p) {
                k := key(p)
                $(..dec)
                if err == ok { err = object_next(p) }
            }
            return err
        }
    }, ok
}

key_of :: fn(t: type, i: int) -> string {                    // non-$ type parameter: compile-time-only
    if tag := ast.field_tag(t, i, Name) { return tag.name }
    return field_info(t, i).name
}
```

The details, point by point:

- `encode` and `decode` are use-site names written at the invocation, so the user sees exactly which names appear.
- `io`, `write_value`, `Parser`, `object_begin`, `Syntax` and the other unqualified names are quote identifiers. They resolve in `std/json` even though some are internal, and the user's module does not import `std/io`.
- `v.$(f.name)` is a use-site field name. Internal fields are therefore accessible exactly when `@json.derive` is invoked in `Point`'s own module.
- `err`, `k` and `p` are marked and can never clash with user names.
- A type error in a generated line is reported at `@json.derive`, with the quote position in human output.
- Nested struct fields are handled by `write_value`'s type switch on `any`, or by deriving for the nested type first.

Comparisons:

- **Rust serde** `#[derive(Serialize)]` is a proc-macro crate, compiled for the host, that parses token streams with `syn`. Compile cost is a well-known pain point, and `#[serde(rename)]` attributes play the role of `#tag json.name`. W runs the derive over `type_info` (no parsing) in the interpreter, cached by inputs.
- **Zig** needs no derive: `std.json.stringify` uses `@typeInfo` plus `inline for` in a generic function. W rejects `inline for` (§8), so the loop over fields lives in a macro.
- **Jai** does this with `#insert #run gen(T)` over string building, or with runtime type info. W's version is hygienic, positioned, and not string-based.
- **Nim** uses a macro over `getTypeImpl`. **Scala 3** uses `derives` with `Mirror` and `inline`; it is typed, but needs given and implicit resolution, which W does not have.

### (b) `assert_eq`, with both operands' source in the message

```
// std/check
ast :: import "std/ast"

// @check.eq(a, b): asserts a == b; a failure shows both operands as written and their values.
pub eq :: fn(a: code, b: code) -> code {
    return #quote {
        left := $(a)
        right := $(b)
        assert(left == right, "check.eq(%, %): % != %", $(ast.text(a)), $(ast.text(b)), left, right)
    }
}
```

```
test "sum" {
    xs := [3]int.{1, 2, 3}
    @check.eq(sum(xs[..]), 7)
    @check.eq(len(xs), 3)            // a second `left`: different mark, no E0304
}
```

The failure report is normative except for the message text, which is built from `ast.source`, itself normative:

```
test "sum" ... FAIL
trap: assert: check.eq(sum(xs[..]), 7): 6 != 7
  at t.w:3:5 in test "sum"
  condition: left == right
```

`ast.text(a)` is the exact source (`sum(xs[..])`). `left` and `right` cannot capture a user variable called `left`, and `sum(xs[..])` keeps its use-site meaning. The location is the invocation, because `assert` was written in the quote.

Comparisons:

- **Rust** `assert_eq!` is `macro_rules!` plus `stringify!` (token text). **C** uses `#x` (text, no hygiene).
- **Nim** uses `astToStr`. **Julia** `@assert` uses an `Expr` printed with `string(ex)`. **Jai** uses `#expand` plus `#caller_code`.
- W is closest to Rust's version, with exact source text and real hygiene.

### (c) A compile-time-parsed embedded DSL: string interpolation

```
// std/fmtx
ast :: import "std/ast"
fmt :: import "std/fmt"

pub BadFormat :: error "bad interpolation string"

// @fmtx.print(w, "x = {x}, sum = {a + b}\n")  →  fmt.print(w, "x = %, sum = %\n", x, a + b)
pub print :: fn(w: code, format: code) -> (code, Error(ast.Failure)) {
    s := ""
    if lit := ast.node(format).string_lit { s = lit } else {
        return _, BadFormat, .{ at = format, note = "the format must be a string literal" }
    }
    text := ""
    args := ast.list()
    start := 0
    i := 0
    while i < len(s) {
        if s[i] == '{' {
            j := i + 1
            while j < len(s) && s[j] != '}' { j += 1 }
            if j == len(s) { return _, BadFormat, .{ at = format, note = "unclosed '{'" } }
            e, err, d := ast.parse_expr(s[i + 1..j])          // use-site context: refers to the user's names
            if err != ok { return _, BadFormat, .{ at = format, note = d.message } }
            text = ast.join(text, escape(s[start..i]), "%")
            args = ast.push(args, e)
            i = j + 1
            start = i
        } else {
            i += 1
        }
    }
    text = ast.join(text, escape(s[start..]))
    return #quote(fmt.print($(w), $(text), $(..args))), ok
}

escape :: fn(s: string) -> string {                           // "%" → "%%"; compile-time-only (calls std/ast)
    out := ""
    start := 0
    for i in 0..len(s) {
        if s[i] == '%' { out = ast.join(out, s[start..i + 1], "%"); start = i + 1 }
    }
    return ast.join(out, s[start..])
}
```

The key point is that the names inside the string become use-site identifiers. This is explicit capture, and nothing else in the design can do it. An error points at the string literal, which is a direct position: `t.w:9:30: E0921`. `fmt.print`'s constant-argument `requires` then checks the generated call too.

A second DSL that compiles to code is `@re.matcher(is_ident, "[A-Za-z_][A-Za-z0-9_]*")`. It parses the pattern at compile time, builds a DFA, and emits a hidden table `DFA :: $(ast.value(table))` (a materialisable `[N][128]u16`; the name is marked, so it is hidden) plus `is_ident :: fn(s: string) -> bool { … }` looping over it. A **generic plus `#run`** version (`match($pat: string, s: string)` with `TABLE :: #run compile(pat)`) also works, and is preferable when you only need the data. Use the macro when you want straight-line code or a named function.

Comparisons:

- **Nim** `strformat.fmt` / `&"{x}"` is the closest analogue: a library macro with use-site capture.
- **Rust** captures inline `{x}` inside the compiler's built-in `format_args!`, which is not available to libraries.
- **Zig** parses format strings at comptime but has no names, only positional arguments.
- **Julia** `$x` and **Scala** `s"…"` interpolation are built into their languages (Scala allows macro interpolators).
- **Terra/Lua** would generate the code from Lua; the W version is the same idea with a single language.

### (d) A generated `switch` over enum members

```
// std/enums
ast :: import "std/ast"

// @enums.to_string(E, name) declares  name :: fn(v: E) -> string  as an exhaustive switch.
pub to_string :: fn($E: type, name: code) -> code
    requires type_kind(E) == .enumeration
{
    cases := ast.list()
    n := unwrap(type_info(E).enumeration).members
    for i in 0..n {
        m := member_info(E, i).name
        cases = ast.concat(cases, #quote { case .$(m): return $(m) })
    }
    return #quote {
        $(name) :: fn(v: $(E)) -> string {
            switch v { $(..cases) }
        }
    }
}
```

```
Color :: enum { red; green; blue }
@enums.to_string(Color, color_name)
```

**Without a macro** (preferred when a table will do), using M1 alone:

```
names :: fn($E: type) -> [unwrap(type_info(E).enumeration).members]string {
    out : [unwrap(type_info(E).enumeration).members]string
    for i in 0..len(out) { out[i] = member_info(E, i).name }
    return out
}
COLOR_NAMES :: #run names(Color)      // materialised [3]string; index by a dense enum
```

The generated `switch` is exhaustive. If the enum later gains a member, the next build re-expands it, because the expansion recorded `type_info(Color)` as an input. A generated `else` is not needed.

Comparisons:

- **Zig** has `@tagName` built in. **Nim** has `$` for enums built in. **Rust** uses `derive(Debug)` or `strum`.
- **Jai** gets enum names from runtime type info.
- W offers the generic table (no macro) and the macro version (code), and the guidance in §2.9 says which to use when.

### (e) A test-table macro

```
// std/tt
ast :: import "std/ast"

// @tt.cases("name", f, .{a, b, …}, …) declares one test per row: test "name N: ROW" { f(a, b, …) }
pub NotRow :: error "a row must be a literal .{…}"

pub cases :: fn(prefix: string, f: code, rows: ..code) -> (code, Error(ast.Failure)) {
    out := ast.list()
    for i in 0..len(rows) {
        row := rows[i]
        elems := ast.list()
        if c := ast.node(row).composite { elems = c.elems } else {
            return _, NotRow, .{ at = row }
        }
        call := ast.with_pos(#quote($(f)($(..elems))), row)   // traps and "called from" point at the row
        out = ast.concat(out, #quote {
            test $(ast.join(prefix, " ", i + 1, ": ", ast.text(row))) { $(call) }
        })
    }
    return out, ok
}
```

```
check_add :: fn(a: int, b: int, want: int) { assert(add(a, b) == want) }

@tt.cases("add", check_add,
    .{1, 2, 3},
    .{0, 0, 0},
    .{-1, 1, 0},
)
```

`w test` prints `test "add 1: .{1, 2, 3}" ... ok` and so on. Each row is its own test, with its own pass or fail line, and a failure is located at its row.

Comparisons:

- **Rust** `rstest` and `test_case` are proc-macro attributes.
- **Go** writes table tests as a loop inside one test, so the rows are not separate tests.
- **Zig** uses `inline for` over a tuple inside one test.
- **Jai** would build test procedures with `#insert` strings.

### (f) Lint: `no_alloc` functions may not take an allocator or call anything that may allocate

```
// tools/lints/alloc.w   (module tools/lints)
ast  :: import "std/ast"
lint :: import "std/lint"
diag :: import "std/diag"

pub NoAlloc :: struct {}
pub no_alloc :: NoAlloc.{}                                   // #tag lints.no_alloc
pub Allocates :: error "no_alloc function may allocate"
pub no_alloc_check :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    ds := lint.decls(v)
    for i in 0..ast.len(ds) {
        decl := ast.at(ds, i)
        if !lint.has_tag(v, decl, NoAlloc) { continue }
        why := allocates(v, decl, 0)
        if ast.present(why) { diag.report(d, Allocates, lint.loc(v, why), "this may allocate") }
    }
}

// The first parameter or call of function declaration `decl` that may allocate, or absent.
allocates :: fn(v: *lint.View, decl: code, depth: int) -> code {
    c := unwrap(ast.node(decl).const_decl)
    if f := ast.node(c.value).fn_expr {
        for i in 0..ast.len(f.params) {
            p := ast.at(f.params, i)
            t, known := lint.denoted(v, unwrap(ast.node(p).param).type)
            if known && has_allocator(t, 0) { return p }
        }
        if depth < 16 && ast.present(f.body) { return first_alloc(v, f.body, depth) }
    }
    return ast.absent()
}

first_alloc :: fn(v: *lint.View, n: code, depth: int) -> code {
    if ast.node(n).call != none {
        callee := lint.callee(v, n)
        if !ast.present(callee) {
            if !lint.is_builtin_call(v, n) { return n }       // through a function value: Allocator.alloc, …
        } else if !lint.has_tag(v, callee, NoAlloc) && ast.present(allocates(v, callee, depth + 1)) {
            return n                                         // callee in any module: a recorded read
        }
    }
    if ast.node(n).macro_call != none || ast.node(n).insert != none {
        return first_alloc(v, lint.expansion(v, n), depth)   // generated code is checked too
    }
    kids := ast.children(n)
    for i in 0..ast.len(kids) {
        r := first_alloc(v, ast.at(kids, i), depth)
        if ast.present(r) { return r }
    }
    return ast.absent()
}

has_allocator :: fn(t: type, depth: int) -> bool {           // non-$ `type` parameter: compile-time-only
    if t == Allocator { return true }
    if depth > 8 { return false }
    info := type_info(t)
    if p := info.pointer { return has_allocator(p, depth + 1) }
    if n := info.record {
        for i in 0..n { if has_allocator(field_info(t, i).type, depth + 1) { return true } }
    }
    return false
}
```

```
// in the module to check
lints :: import "tools/lints"
#lint lints.no_alloc_check

#tag lints.no_alloc
hash :: fn(s: string) -> u64 { … }
```

The output is `hash.w:14:9: tools/lints.Allocates`, as a warning. With `#lint lint.deny(lints.no_alloc_check)` it is an error and the exit status is 1. Callees in other modules are read through the view, and those reads become part of this module's lint key. Callees that are tagged `no_alloc` are trusted, because they are checked in their own module. Calls through function values are flagged, because every allocation in W is one (the `Allocator` capability).

Comparisons:

- **Rust** clippy lints are compiled into the tool. User-defined lints need dylint or compiler plugins, which are unstable.
- **Go**'s `go/analysis` passes run per package with exported *facts*. W records reads instead, which is simpler and needs no dependency order.
- **Jai**'s metaprogram message loop can check this, but every declaration of the build goes through it.
- **Zig** and **Nim** have no user lint mechanism; Nim relies on effect tracking, `{.raises.}` and `{.gcsafe.}`.

### (g) Lint: every `pub` function has a doc comment or a contract

```
pub Undocumented :: error "pub function without doc comment or contract"
pub documented :: lint.Lint.{ run = run_documented }

run_documented :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    ds := lint.decls(v)
    for i in 0..ast.len(ds) {
        decl := ast.at(ds, i)
        if c := ast.node(decl).const_decl {
            if !c.is_pub { continue }
            if f := ast.node(c.value).fn_expr {
                if ast.doc(decl) == none && ast.len(f.contracts) == 0 {
                    diag.report(d, Undocumented, lint.loc(v, c.name), ast.join(ast.name(c.name), " needs a doc comment or a contract"))
                }
            }
        }
    }
}
```

Enable it in module X with `#lint lints.documented`. Generated `pub` functions (declarations produced by invocations) are covered as well: `lint.decls` lists the invocation, and `lint.expansion` gives its declarations. A team policy decides whether to recurse into them.

Comparisons:

- **Rust** has `#![deny(missing_docs)]` as a fixed lint built into the compiler.
- **Go** has `golint` and `revive`, which run as external tools.
- W's version is 20 lines of W, cached per module.

### (h) Instrumenting every function of a module with `#zone`

Rewriting every function of a module is **not** allowed, because it would be a non-local, hidden transform. There are three explicit options:

1. Per function, visible at each site:

   ```
   // std/prof
   pub NotLiteral :: error "@prof.zoned needs a function literal with a body"
   pub zoned :: fn(name: code, f: code) -> (code, Error(ast.Failure)) {
       if fx := ast.node(f).fn_expr {
           if ast.present(fx.body) {
               g := fx
               g.body = #quote { { #zone $(name) { $(..unwrap(ast.node(fx.body).block)) } } }
               return ast.make(ast.Node.fn_expr(g)), ok
           }
       }
       return _, NotLiteral, .{ at = f }
   }
   ```

   ```
   parse :: @prof.zoned("lexer.parse", fn(src: string) -> (Ast, Error) {
       …
   })
   ```

   The zone covers the body, while contracts stay outside it.
2. Whole module, with no source change: the existing `[later]` `--instrument=functions`, plus a new driver filter `--instrument-only=PREFIX[,PREFIX…]`. This is build configuration, costs nothing in the source, and already records every invocation, including inlined ones.
3. Enforced explicitness: a lint (like (g)) that reports every function in module X not wrapped in `@prof.zoned`. Every site is explicit, and none can be forgotten.

Comparisons:

- **Rust** `#[tracing::instrument]` is an attribute macro that rewrites the function. W's option 1 is the explicit form of it.
- **Jai**'s message loop or `#modify` can inject code into every procedure silently. That is rejected here.
- **Zig** and **Tracy** use manual zones, which is what W's `#zone` already is.

---

## 8. Rejected alternatives

- **Token-stream macros** (Rust `macro_rules`, proc macros). Tokens have no normative structure beyond the lexer. Every proc macro re-parses with its own parser (`syn`), which makes it slow and lets it drift from the language. W already has a normative grammar, so macros get trees.
- **String splicing** (today's `#insert "…"`, Jai's common idiom, C preprocessor). There is no hygiene, positions are poor, strings must be re-parsed, and errors are reported as offsets into generated text. It survives only as the explicit `ast.parse_*`.
- **Unmarked macro calls** (Lisp, Nim, Jai `#expand`, Scala `inline`). These fail "visibly compile-time", and type-directed auto-quoting at ordinary calls gives `m(x)` two meanings.
- **`#name(args)` for invocation.** It would collide with every future directive, and it turns the closed directive set (E0106) into an open one. `@` is free (today it is E0105) and is used for exactly one thing.
- **Typed quotes** (Scala 3 `Expr[T]`, Nim `typed` macros). The arguments would have to be type-checked before expansion, without their expected type. That couples expansion to checking order and makes cache keys depend on types. Syntax-only macros, delegating to generics, cover the examples. Typed arguments remain a possible later addition.
- **Attribute macros that rewrite their declaration** (Rust `#[attr]`, Python decorators), and **Jai `#modify` and the compiler message loop.** Both are hidden or global transforms. Jai's loop makes every build pay for a metaprogram that sees every declaration. W has inert tags, explicit declaration macros and wrapping expression macros instead.
- **Module-wide transforms or "lifted" helper declarations from expression macros.** Body jobs would then add module-scope names, which serialises checking. Expression macros can use an immediately called function literal (`fn(…) {…}(args)`, valid today) for statement-shaped code. Declaration macros can create hidden helpers.
- **Zig-style `inline for` / comptime loop unrolling in generics.** It would need per-iteration checking semantics inside generic bodies and a second form of compile-time control flow. Macros cover the use cases and leave generics simple.
- **Exposing the compiler's internal AST** (w1's 20-byte nodes, stage0's structs). That would violate "rewritable from the spec" and freeze w1's internals.
- **Full Racket scope sets.** One mark plus an origin module per identifier is enough, because W has no local macros and no nested quotes (so no macro-defining macros). It is much cheaper.
- **An implicit context or allocator argument to macros.** Code is built in the compiler's store, as type functions create types, so no capability is needed. Macros that need I/O receive `#system` explicitly.
- **External lint tools / plugins** (clippy-style binaries, dylint). They are not portable, cannot share the checker's results, and are not sandboxed. **Go-style facts** for cross-module lints were rejected too: recorded reads are simpler, need no ordering by dependencies (import cycles are allowed), and give exact invalidation.
- **New E-codes for user lints.** E-codes are the language's namespace. Canonical error names are unique and need no registry.
- **Signature-only compile-time-only functions.** These would make any helper that calls `std/ast` or loops over field types impossible without odd signatures. Inferring through calls rides on the existing purity edges. Non-`$` `type` parameters are then the explicit marker for helpers that hold types.

---

## 9. Milestones and implementation cost

Each milestone is useful on its own. All of them are w1 work unless noted. stage0 stays at v0 and only parses (M0).

| M | Content | Useful alone for | Size (rough) |
|---|---|---|---|
| **M0** spec + parsers (stage0 and w1) | apply §3–§4 to the spec; lexer: `@`, `$(`, `#quote`/`#tag`/`#lint`; parser: all new productions, shape checks E0222–E0225, E0109; E0001 for every new construct (`v0.later.syntactic`); conformance tests for parsing and E0001 | the spec is frozen; both compilers keep `conf.impl.later` | stage0 ~250 lines of C; w1 ~350 lines |
| **M1** compile-time-only functions + `type_info` | `ct.only.*` (bodies, inference on the purity pass, E0485 at roots); `TypeInfo` and the accessors, `offset_of`; replaces the `[later]` `type_info` | `#run` tables (enum names), reflection helpers, better type functions | ~800 |
| **M2** code values + expression and statement macros | `code`, `#quote`, `$( )`, `std/ast` (node, make, valid, lists, format, source, parse_*), `#insert` and `@` in expression and statement positions, hygiene marks, synthetic files, `macro.loc.rule`, E0911/E0920–E0922/E0924, limits | (b) `check.eq`, (c) interpolation, (h) `prof.zoned`, `#insert` of code | ~2 500 |
| **M3** declaration macros + tags | module-scope invocations as units, waiting lookups, hidden declarations (`NAME@K`, E0923), generated tests, `#system` in macro arguments; `#tag`, tag queries, `ast.doc`, `ast.decl_of` | (a) derive, (d) enum switch, (e) test tables, regex matchers | ~1 300 |
| **M4** lints | `#lint`, `std/lint` View over checker annotations, warnings, `diag.lint.*`, `--lint`, memoisation within a build, parallel lint jobs | (f), (g), project policies | ~1 300 |
| **M5** speed and tooling | cross-build cache for expansions and lints (with `#run`'s), `--profile-compiler` zones, `--profile-compiler-summary`, `w expand`, `--instrument-only` | large projects, CI | ~900 |
| **M6** bootstrap | once open question 1 is decided: w1's own sources may use macros (e.g. a derived AST dumper, generated keyword tables) | dogfooding | — |

M2 and later are about 7 000 lines of W. The largest parts are `std/ast`'s mapping, which must be specified in both directions, and hygienic resolution in the checker. Neither touches the backends.

---

## 10. Conformance tests (outline)

Each test names its rule IDs (§0.3 convention).

- `00-conformance/later_*`: one file per new construct (`@m()`, `#quote`, `$(` inside a quote, `#tag`, `#lint`, statement and expression `#insert`), each giving E0001 at every occurrence (`v0.later.syntactic`); parsing of every new production (LL(1) cases: `$(` with and without `..` in parameter, field and member lists, leading splices in `switch`, quote lists with `pub`/`test`/`case`/`else`).
- `02-syntax/`: E0109, E0222, E0223, E0224, E0225; the E0210 amendment.
- `13-ct/type_info/`: one test per `TypeInfo` variant and accessor; `distinct`; `offset_of`; incomplete type → E0907; compile-time-only functions (type locals in type functions, non-`$` `type` parameter, E0486 for a non-comptime type in a type position, E0485 when `main` calls a compile-time-only function, inference through a helper that calls `std/ast`, E0906 for a materialised compile-time-only function value).
- `06-decl/tags/`: forms; several tags on one item; E0912; values through `ast.type_tag`/`field_tag`/`member_tag`/`variant_tag`; `ast.doc` cases (blank-line break, tags in between, fields).
- `24-code/`:
  - quote evaluation order;
  - every row of the unquote conversion table (code, string in each position, type, int/float/enum/Error/function values), E0924, a `requires` trap for a wrong category (E0901);
  - list splices;
  - `code` constants; `code` at run time (E0485); `$c: code` (E0813);
  - the round trip `node(make(n)) == n` for every variant;
  - the program-text mapping for every production, through `ast.format` golden lines;
  - `ast.format` canonical rules (spacing, parentheses by precedence, escapes);
  - `ast.source` exactness (comments and line breaks inside);
  - `parse_*` errors and offsets; `ast.equal`; `push`/`concat` semantics;
  - `ast.VERSION`.
- `24-macro/`:
  - categories: expression, statement and module scope, absent results, E0922;
  - callee rules E0920; arity E0460/E0461; spread E0481; non-comptime argument E0486; `#system` argument with a file read; failure E0921 at an argument and at the invocation;
  - hygiene:
    - no capture in either direction;
    - definition-site private access;
    - E0314 for a literal field name versus success for `$(name)` in the same module;
    - `ast.ident` capture; `ast.fresh`; two expansions in one block;
    - a hidden declaration is invisible (E0301), is not `pub` (E0923), and has the display name `NAME@K` in a trap report;
    - nested-expansion contexts;
  - phasing:
    - a forward reference to a generated name;
    - a waiting `m.X` from another module;
    - a self-cycle and a mutual cycle (E0907 at the first invocation);
    - duplicate generated names (E0302 at the invocation);
    - generated test order and names (E0004);
    - expansion per instantiation in a generic body;
  - locations: the trap location at the invocation, at argument syntax and through `with_pos`; the `condition:` line in canonical form; `called from`;
  - limits: E0990, E0991, E0902 inside a macro;
  - determinism: the same output under any `--jobs`.
- `24-lint/`:
  - codes output lines; a warning leaves exit status 0 and the program runs; `lint.deny` and `--lint=deny` give exit 1 and no output; `--lint=off`;
  - a lint that traps (E0901 at the `#lint` operand); no lints run when the program has errors;
  - sorting and deduplication with names; enabling the same lint twice;
  - view queries (`type_of`, `denoted`, `target`, `callee`, tags, `doc`, `is_pure`, `expansion`); cross-module reads.
- `23-instr/`: `#zone` and `#count` in generated code (deterministic summary); with `--profile-compiler-summary` (M5) the `expand`/`lint` lines.

---

## 11. Open questions for the user (each has a recommendation)

1. **Second implementation.** stage0 implements only v0 (design.md §13), so §24 would have one implementation, w1. Either stage0 implements §24 too (a large amount of C89), or the §24 conformance tests run on w1 only until another implementation exists. In that case w1's own sources stay macro-free while stage0 must build w1. **Recommendation:** w1 only. stage0 parses everything and reports E0001 (M0). Revisit when the differential bootstrap check is retired.
2. **The invocation sigil.** `@m(args)` (recommended: it is free today, distinct from the closed `#` directive set, and short enough for `@check.eq`) or `#insert m(args)` everywhere (no new token, but verbose, and auto-quoting would then depend on the callee's signature inside an otherwise ordinary call). **Recommendation:** `@`.
