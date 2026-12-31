> **Planning input** for the roadmap milestone "MX: macro fixes and
> diagnosability" (`docs/roadmap.md`). A read-only review of main at
> 46c8b8a (2026-12-31). Repro files it names were not kept; each finding
> states its case. **Retire:** delete this file when MX is done (fixes
> become conformance tests; the diagnostics become spec text and goldens).

# Review: code as data, macros, hygiene, lints (spec §24, §6.6, §18.10–18.13)

Read-only review of w1 at main (46c8b8a). Every finding marked CONFIRMED was
reproduced with `build/bin/w1` and `W_STD=std`; the repro programs are next to
this file. To run one: `./r.sh run FILE.w` (or `check`, `test`). PLAUSIBLE means
found by reading the code and not reproduced.

## Ranked findings

### 1. HIGH: internal compiler error (`lower: internal error (expr)`) when a macro gets an erroneous enum, and the real error is lost. CONFIRMED
- Where: lower/lexpr.w:341. It is reached from compile-time evaluation of `type_info(T)` when T's declaration has an error. Rules: diag.report.cascade, ct.*.
- Repros: `empty_to_string.w`, `empty_from_string.w` and `empty_flags.w` use `@enums.to_string`, `@enums.from_string` and `@flags.derive` on `Empty :: enum {}`. `bad_type_arg6.w` is a minimal user macro. `bad_type_info_run.w` shows the same crash without macros, through `#run g(Empty)`.
- Expected: `E0413` at 4:10 (an enum needs at least one member), and nothing else.
- Actual: the compiler aborts with `trap: panic: lower: internal error (expr)`. E0413 is never printed. `w1 check` crashes the same way.
- Control: `bad_type_arg2.w` and `bad_type_arg5.w` are generic macros that do not call `type_info`. They give E0413 correctly.
- How it surfaces: the std macros reach this path whenever the user's enum has an error. The underlying bug is in compile-time evaluation, not in the macros.
- Fix: skip a compile-time evaluation (and so a macro expansion) when a `$` argument, or a type the thunk would lower, is absorbing or comes from a declaration with S_ERR. Fail it silently (cascade) instead of lowering. Also make the lowerer report "erroneous value" as a failed evaluation rather than `panic`.

### 2. HIGH: hygiene leak: `ast.with_pos` breaks names from an outer quote. `@check.table` cannot be used inside a macro. CONFIRMED
- Where: compiler/src/syn/copy.w, `cp_tok`:
  - In the CM_REPOS case, view tokens lose their origin and get `ctx = 0`.
  - In the CM_SPLICE branch, `if info.ctx == 0 { if cp.use_ctx != 0 { o.aux = alias(s, o.aux, cp.use_ctx) } }` then aliases them a second time.
- Rules: macro.hyg.resolve, macro.hyg.nested, code.ast.positions.
- Repro `nested_withpos.w`: an outer quote declares `y := 41` and invokes an inner macro on `y`.
  - `@direct(y)` works.
  - `@moved(y)` returns `ast.with_pos(#quote($(e) + 1), e)`, and fails with `E0301 undefined name 'y'` at the outer invocation.
- Repro `nested_table.w`: the same failure through `@check.table(same, .{y, 1})` written in a quote gives `E0301 'same'`.
- Expected: the program compiles. `with_pos` only changes positions (code.ast.positions). A view's identifier keeps its context and mark (macro.hyg.mark: "Identifiers that already have a mark keep it").
- Actual: the view's identifier is already an alias. It loses its "program text" status and is aliased again with the inner callee's context (macro.hyg.nested is meant only for `ast.ident` and `parse_*` identifiers).
- Fix: in CM_REPOS, keep `TokInfo.file/tok` (the position override already lives in `npos`). Or mark such tokens "final name", for example with a reserved ctx value, so that CM_SPLICE neither treats them as use-site `ast.ident` names nor applies `use_ctx`.
- Missing test: a `24-macro` test with `with_pos` in a nested expansion.

### 3. MEDIUM-HIGH: a quote context is found only among the last 8 contexts. With 9 or more modules in one expansion, bindings come apart. CONFIRMED
- Where: compiler/src/syn/syn.w:414-425, `quote_ctx`, which searches only `s.ctxs.n - 8 .. n`. On a miss it pushes a *second* context for the same (M, k). `alias(name, ctx)` then gives different names to identifiers that have the same (M, k). Rules: macro.hyg.resolve, macro.hyg.unique.
- Repro `ctx_window/` (directory program, `./r.sh run ctx_window`): one macro concatenates the quotes of modules m1…m10 (`t := i`) and then m1's `assert(t == 1)`.
  - Expected: it runs, because m1's `t` binds m1's `t`.
  - Actual: `main.w:30:5: E0301 undefined name 't'`.
- Control: `ctx_window5/` (5 modules) runs.
- Fix: a hash map (m, k) → ctx index, like `amap`.

### 4. MEDIUM: `NAME@K` is numbered in expansion order, not in location order. CONFIRMED
- Where: compiler/src/check/macro.w:664-667. `c.nhidden[m] += 1` runs when the first hidden declaration of an expansion is declared. Rule: macro.hyg.hidden ("K numbers from 1 the expansions … in the order of their locations").
- The design record says otherwise. design.md decision 76(3) says "K counts … in expansion order (deterministic because expansion order is)", so the implementation and the spec disagree on purpose.
- Repro `k_order.w`: `@mk(Later, first)` at line 18 uses type `Later`, which `@mk2` at line 19 declares. The lookup waits, so line 19 is expanded first.
  - Expected: the trap in `first`'s helper reports `main.helper@1`.
  - Actual: `main.helper@2`.
- Why it matters: expansion order depends on waiting lookups, cycles and the order in which other modules are checked. None of that is specified, so a second implementation would number differently. Canonical names (type_name) are observable.
- Fix: after the module's declaration phase, sort its hidden-declaring expansions by (display path, invocation location, nesting pre-order) and assign K then. Display names are only needed after checking. Alternatively, change the spec, but then expansion order has to become normative.

### 5. MEDIUM: `@check.eq`/`ne`/`near`/`contains` reject untyped literal operands. CONFIRMED
- Where: std/check/check.w:13-17 and the other macros: `left := $(a)` and `right := $(b)` are typed separately. Rule: std.macro.check ("trap unless `a == b`").
- Repro `check_eq_untyped.w`:
  - `x : u8 = 1; @check.eq(x, 1)` gives `E0445 the operands have different types u8 and i64`, located at the invocation.
  - `@check.near(y, 0.5, 0.01)` with `y: f32` gives the same with `f32` and `f64`.
- Expected: the tests pass, since `x == 1` is valid W.
- Fix: when an operand is syntactically an untyped literal expression (int, float or char literal, or `-`/`~`/parens of one), give it the other operand's type: `right : type_of(left) = $(b)` (or symmetric). The macro can decide this from syntax. State the rule in std.macro.check.

### 6. MEDIUM: the "called from" line of a compile-time trap in a macro points at the macro's `fn` token, not at the invocation. CONFIRMED
- Where: compiler/src/lower/lcode.w:132. In `macro_thunk`, `l.stmt_tok = fe.tok` is the macro declaration's `fn` token, and the thunk's call site is built from it. Rules: macro.call.meaning, trap report §17.2.
- Repro `dbg/b_ct_trap.w` (= the coordinator's t.w): the trap reports `called from t.w:1:9`, but the invocation is at 7:12.
  - `table_named_row.w`: `called from std/check/check.w:68:14`.
  - `cascade_bad_field.w`: `called from std/derive/derive.w:25:11`.
- Fix: leave the thunk frame (IRF_THUNK) out of "called from" chains, since the diagnostic is already at the invocation. Or print it as `called from the expansion of @boom at t.w:7:12`.

### 7. MEDIUM: module-scope expansion is quadratic. CONFIRMED (timings)
- Where: compiler/src/check/macro.w:621-624 does a linear search of the file's item list for the invocation. compiler/src/syn/copy.w:`insert_items` then copies the whole item list on every expansion. Rule: none (performance).
- Data from `mods_N.w`, N one-line `@mk(cK)` invocations:

  | N | time (s) |
  |---|---|
  | 1000 | 0.65 |
  | 2000 | 1.0 |
  | 4000 | 5.9 |
  | 8000 | 20.4 |

  Statement-position invocations (`many_N.w`) scale close to linearly: 2000 in 0.46 s, 8000 in 2.6 s.
- Fix: keep, for each file, a map from item node to list index. Better, collect the items generated during the declaration phase and splice them into the list once, or keep the root list as a growable vector.
- PLAUSIBLE secondary scans (each linear):
  - `depth_of` (macro.w:88) scans all expansions;
  - `hidden_k` (macro.w:700) is called per display name;
  - `tag_value` and `lint_tag` scan all tags per query;
  - `lint_emit` scans all files per report.

### 8. MEDIUM: `@soa.derive` of an empty struct generates code that does not compile. CONFIRMED
- Where: std/soa/soa.w:60-64. `err := ok` is never read when there are no fields. Rule: std.macro.soa.
- Repro `soa_empty.w`: `None_ :: struct {}`.
  - Expected: it compiles and runs (exit 0).
  - Actual: `E0502 the Error variable 'err' is never read`, at the invocation.
- Fix: emit `err := ok` only inside `allocs`, or add `_ = err`. Add an empty-struct case to std/soa's tests.

### 9. LOW-MEDIUM: `ast.format` drops `#tag`s, which breaks the round-trip guarantee of code.ast.format. CONFIRMED
- Where: compiler/src/syn/text.w has no tag handling at all. Rules: code.ast.format ("parse_list of the canonical text gives an equal tree"), decl.tag.form.
- Repro `format_tags.w`:
  - Expected: the text contains the tags and the round trip is `true`.
  - Actual: `X :: struct { f: int } / false`.
  - `tags_edge.w` also shows `ast.format(ast.decl_of(Made))` without its tags.
- Spec gap: §24.3 does not say how tags are spelled in canonical text (`#tag e X :: …` on one line? separated by `;`?).
- Fix: specify that a tag is written `#tag E ` before its item, then implement it.

### 10. LOW: a failure's `at` in another file is ignored. CONFIRMED
- Where: compiler/src/check/macro.w:305-307, `if p.file == c.file { t = p.tok }`. Rules: macro.fail.report, macro.loc.rule (direct positions "come from … `ast.decl_of`").
- Repro `fail_other_file/`: `at = ast.decl_of(shapes.Shape)`.
  - Expected: E0921 at shapes/shapes.w:2:5.
  - Actual: `main.w:12:12`.
- The same applies to diagnostics about spliced views of other files (copy.w `cp_tok` CM_SPLICE: a token from another file gets `synth`, positioned at the invocation).
- Fix: either allow a diagnostic of the invocation's unit to be located in another file (diag.add already takes a file), or have the spec say that positions in other files count as indirect. This is a spec ambiguity either way.

### 11. LOW: a non-call expression spliced in statement position gives E0922, but the spec says E0210. CONFIRMED
- Where: compiler/src/check/macro.w:574-576. Rule: macro.splice.category ("an expression (an expression statement; `stmt.expr.call` applies)"), stmt.expr.call = E0210.
- Repro `stmt_expr_noncall.w`:
  - Expected: `7:5 E0210`.
  - Actual: `7:5 E0922`.
- No conformance test covers this.
- Fix: use code 210, or change the spec's wording.

### 12. LOW: a local constant function is accepted as a macro callee. CONFIRMED
- Where: compiler/src/check/macro.w:328 (`O_DIRECT` is the only check). Rule: macro.call.callee ("P must denote a module-scope function", E0920).
- Repro `callee_local.w`: `m :: fn(e: code) -> code {…}` declared inside `main`, then `@m(0)`.
  - Expected: E0920 at 5:13.
  - Actual: accepted.
- Related: `callee_alias.w` (`alias :: id`; `@alias(0)`) is accepted. Whether an alias "denotes a module-scope function" is ambiguous in the spec.

### 13. LOW: `@check.table` row checks. CONFIRMED
- Where: std/check/check.w:70-75. Rule: std.macro.table ("composite literal `Ri` (written `.{…}`, without a type) … A row that is not such a literal is a failure").
- `table_typed_row.w`: the typed row `P.{2, 2}` is accepted. Expected: `NotARow` (E0921 at the row).
- `table_named_row.w`: `.{a = 1, b = 1}` gives E0901, a `requires` trap inside std/check (`the quote's result is not a valid tree`). Expected: a `NotARow` failure at the row. The spec is silent on named elements.
- Fix:
  - check `lit.type` is absent;
  - reject `field_init` elements with `NotARow`, `at = row`.

### 14. LOW: error cascades into macro bodies. CONFIRMED
- Rule: diag.report.cascade.
- `cascade_bad_field.w`: a field type `??int` (E0403) makes `@derive.eq` trap with E0901 (`the quote's result is not a valid tree`), a second error caused by the first. Same fix as #1: don't evaluate a macro whose `$` type argument has an error.
- `cascade_bad_field2.w`: the field type is a typo (`o: Nope`). It is reported only as `E0907` at the invocation, with no E0301.
  - This is arguably what macro.phase.lookup and macro.phase.cycle say, since `Nope` could be declared by the very expansion that needs `Q`. But it means every typo in a type used by a module-scope derive becomes a cycle error.
  - The spec should say whether this is E0907 or E0301. See the ambiguities below.

### 15. LOW: `@soa.derive` of a struct with a field named `len`. CONFIRMED
- Repro `soa_len.w`: gives `E0410 duplicate field 'len'` at the invocation.
- std.macro.soa does not say what happens. It should require `NotAStruct`, or name the length field something that cannot collide.

### 16. PLAUSIBLE: `ast.with_pos` of a list returns the list unchanged
- Where: copy.w `with_pos`: `if e.list { return h }`. Rule: code.ast.positions ("`c` with `like`'s position").
- Effect: `with_pos(#quote { … }, arg)` positions nothing.
- Fix: apply it to each item, or have the spec say that lists are unchanged.

## Checked and found correct (no finding)
- Hygiene in both directions, at statement and module scope: `hyg_leak_out.w` (E0301 as expected) and `hyg_module_capture.w` (21).
- Label hygiene: `hyg_label.w`.
- Parameter uniqueness across contexts: `hyg_params.w`.
- Generic macro with a non-leading `$` parameter: `gen_order.w`.
- Invocations in type positions: `type_position.w`.
- `defer @check.eq`: `defer_macro*.w`.
- derive on distinct structs, optionals and arrays: `derive_edge.w`.
- soa on a type-function instance: `soa_generic.w`.
- Tags on macro-made and instance types: `tags_edge.w`.
- Hidden type names: `hidden_type_name.w`.
- std/ast parse and format edge cases: `ast_api.w`.
- Lint `expr_type`:
  - on untyped literals: `lint_untyped.w`;
  - in instantiated generic bodies, where it correctly gives none: `lint_generic.w`.
- `discarded_errors` through an invocation: `lint_discard_inv.w`.
- Nested quotes: rejected with E0223.

## Spec text a second implementation could read differently
1. **macro.hyg.hidden K order** contradicts design decision 76(3). The order of "expansion" is not normative anywhere (#4).
2. **macro.splice.once and duplicated arguments.** If a macro splices an argument that contains `@inner(…)` twice (`$(e) + $(e)`), is `@inner` "one invocation", expanded once, or one per copy? w1 expands each copy.
3. **macro.call.callee.** Does `alias :: id` (a constant whose value is a function) or a local constant function "denote a module-scope function"? (#12)
4. **macro.phase.lookup / macro.phase.cycle.** When a misspelled name inside a type that a pending expansion needs is looked up, is it E0907 or E0301? (#14) A rule such as "a lookup made while completing a declaration that an expansion of the same module needs is decided as if the expansion produced nothing" would make the result E0301.
5. **macro.loc.rule across files.** Direct positions in another file (from `decl_of`) are primary locations. Can a diagnostic of the invocation's unit be located in another module's file? (#10)
6. **code.ast.format** does not say how tags are spelled (#9).
7. **code.ast.positions.** `with_pos` on a list, and on a `like` without a position (#16).
8. **std.macro.check** does not say how untyped operands are typed (#5).
9. **std.macro.table** does not cover rows with named elements or typed rows (#13).
10. **std.macro.soa** does not cover a field named `len` (#15).
11. **std.lint.view.**
    - `lint.expansion` of an invocation in a generic body: the std/lint doc says absent, but §18.11 does not say.
    - Whether `decls` includes spliced items: `documented` skips spliced `pub` declarations, but §18.11 does not say so.
12. **macro.hyg.access for views of program text that are themselves spliced.** Their identifiers are already aliases. The spec covers this only through "keep their mark". A note that views carry their context would help.

## Diagnosability

Repros are in `dbg/`, run with `../r.sh run FILE`. (`a_arg_type.w` and `b_ct_trap.w` are copies of the coordinator's m.w and t.w.)

**(a) Type error in generated code.**
- `a_arg_type.w`: the error is reported only at the argument `21` (`E0445 … i64 and string`). Nothing says that `@twice` or its quote was involved.
- `a_quote_type.w`: the error is at the invocation `@mk(21)`. The message does not say that the `"x" + …` comes from the quote at line 3.
- `a_stmt_type.w`: `@check.eq(x, "1")` gives "operands have different types u8 and string" at the invocation, with no hint that the comparison is `left == right` inside std/check.
- Missing in all three: "in the expansion of @mk at F:L:C", "written by the quote at Q:L:C", and the expanded code.

**(b) A macro body traps at compile time.**
- `b_ct_trap.w`: the primary location (the invocation, 7:12) and the frame inside the macro (`at t.w:2:5 in main.boom`) are good.
- But the last frame, `called from t.w:1:9`, is wrong (#6).
- For std macros the chain shows generic instance names (`std/derive.eq(main.Q)`), which helps.

**(c) A macro returns a failure.**
- `c_failure.w`: `E0921 the expansion failed: no good: the argument must be a name`, at the argument. Good.
- Missing: the macro's name ("@m failed"), and for `std` failures the error's qualified name (`std/enums.NotAnEnum`).

**(d) Nested macros fail deep in a chain.**
- `d_chain.w`: the failure of `@inner`, two levels down, is reported at `@outer(5)` as "the expansion failed: no good: inner failed". `@inner` and `@mid` are never named.
- `d_chain_type.w`: a type error written by the innermost quote is reported only at `@outer`.
- `d_chain_trap.w`: a compile-time trap shows the frames inside `inner`, but not the expansion chain outer → mid → inner.
- Missing: the chain of invocations, which macro.loc.rule already computes implicitly.

**(e) A hygiene problem makes a name not resolve.**
- `e_hygiene.w`: `undefined name 'sys'` at the invocation. Nothing says that `sys` was written in a quote at line 4 and therefore resolves in the macro's module, not at the use site.
- `e_hygiene_nested.w` (bug #2): `undefined name 'y'` at the outer invocation, while `y` is plainly declared two lines above in the same quote.
- Missing: the name's context ("quote context of module main, expansion #3"), where it was written, and a hint such as "pass it as an argument, or use ast.ident for a use-site name".

**(f) A lint misfires.**
- `f_lint_trap.w` (run `../r.sh check --lib f_lint_trap.w`): a trap in a lint is E0901 at the `#lint` operand, with frames through `std/lint.run_lint`. Usable.
- A lint that reports at a wrong place has no tool to inspect what the view answered. There is no way to dump `decls`/`expansion`/`expr_type` for a node.
- Reports on synthetic code all collapse onto the `#lint` operand (std.lint.loc).
- Missing: a debug dump of the view, and the lint's name and run in the diagnostic. The name is shown as `warning[main.Typed]`, but not which `#lint` produced it.

**(g) A run-time trap in generated code.**
- `g_runtime.w`: `trap: division: division by zero at g_runtime.w:6:12 in main.main`. That is the location of `@mid` (correct by macro.loc.rule), but the expansions involved (`@mid` → `@div`) and the quote line are not shown.
- `g_hidden.w`: `in main.check_@2`. The user cannot map `@2` to an invocation without counting expansions, and the count follows #4's order.
- Missing: an "expanded from" chain in trap reports. It could be informative, emitted after the normative lines.

**`w1 expand`:** it does not exist (`w1: unknown command 'expand'`). The §24.7 note and design §16.1 M5 list it as informative.

### Proposed features and formats
1. **Expansion chain in every diagnostic and trap that macro.loc.rule locates indirectly.** Add informative note lines after the primary line, innermost first:
   ```
   F:L:C: error[E0445]: the operands have different types string and i64
     in the expansion of @mk at F:6:10
     written by the quote at F:3:12: "x" + 21
   ```
   The checker already has `Exp` records (file, node, depth). Each record needs the parent expansion and, per synthetic token, the quote file and token. CM_QUOTE knows both. For example, add `TokInfo.qfile/qtok` and carry them into a side table on CM_SPLICE. The `--diag-format=codes` lines stay unchanged, so the conformance suite is not affected. Make the chain normative-optional, as the human format is today.
2. **Failures name their macro and error:** `E0921: @enums.to_string failed: std/enums.NotAnEnum (the type is not an enum type): main.Point`, with the same chain as item 1 for nested invocations.
3. **Hygiene hints on E0301.** When the missing name has quote context, say so: `undefined name 'sys' (written in the quote at F:4:36; quote names resolve in module main, not at the invocation; pass it as an argument)`. Name fresh identifiers `ast.fresh("x")`.
4. **Trap reports for run-time traps in generated code:** an informative `expanded from @div at F:3:38, from @mid at F:6:12` line after `at …`, and in `called from` frames. The chain is static (from the site table), so it costs nothing at run time.
5. **Fix `called from` in compile-time traps (#6).** The last frame is the invocation: `called from the expansion of @boom at t.w:7:12`.
6. **`w1 expand FILE [--at L:C] [--depth N]`.** It prints each expansion in canonical form (`ast.format`, one item per line, indented by nesting), with its invocation location and the K of hidden declarations, for example:
   ```
   @gen at hidden_trap.w:12:1 (hidden K=2):
     check_@2 :: fn(x: int) { assert(x > 0) }
     broken :: fn() { check_@2(0) }
   ```
   Use the canonical text so the output is stable and testable. The output can be informative, but a fixed format lets `20-driver` test it.
7. **`--explain-expansion` on errors:** print the expanded code of the innermost expansion involved, with a caret on the construct.
8. **Lint debugging:** `w1 check --lint-trace=NAME` prints each view query and its answer, plus which `#lint` (file:line) produced each report.
9. **Number hidden names in location order (#4),** so that `NAME@K` can be predicted from the source, and print the map `K → invocation` in `w1 expand`.
10. **Cycle diagnostics (E0907):** list the cycle, for example `@derive.eq at 4:1 needs Q (3:1), whose field type 'Nope' is not declared yet, and @derive.eq might declare it`. Better still, adopt the resolution of ambiguity 4 so that a typo is E0301.
