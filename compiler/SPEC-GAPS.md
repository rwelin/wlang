# Spec gaps found while writing w1

w1 is written from `docs/spec.md` and the conformance suite alone (stage0's
sources are not consulted). This file records every place where the two
did not determine what w1 has to do: the question, and the assumption w1
makes. Where a conformance test settles the question, the test is named.
Each entry should become either a spec sentence or a conformance test.

Status: **RESOLVED** = settled in `docs/spec.md` (rule IDs given) and pinned by conformance tests, by the maintenance passes after milestones 6a and 6c-2 (G27, G28: `docs/ir.md`, informative); the entries keep the original question for reference. Former statuses: **open** = not settled by spec or tests; **test** = settled by a
conformance test but not by the spec text; **conflict** = the spec text and a
test disagree (w1 follows the test).

## Milestone 6a (lexer, parser, diagnostics, driver)

### G1 — E0220 location: `fn` token, not the first contract keyword (RESOLVED)

- **Rule:** `syn.fn.contract_body` / Appendix C row E0220 ("contracts
  without a body … at the first contract keyword").
- **Question:** the tests `03-syntax/contracts_without_body` and
  `03-syntax/contract_then_explicit_semicolon` expect E0220 at the column of
  the `fn` keyword (the `unsafe` keyword for `unsafe fn`), not at
  `requires`/`ensures`.
- **Assumption:** w1 follows the tests: E0220 at the first token of the
  function signature.
- **Resolution:** **RESOLVED** (`syn.fn.contract_body`, Appendix C E0220): the tests were right; the spec now says E0220 is at the first token of the signature — `fn`, or `unsafe` for `unsafe fn` (new test `03-syntax/contracts_without_body_unsafe`; stage0 had reported `unsafe fn` at `fn` and was fixed). w1 needs no change.

### G2 — which lexical error is "first" when one token has several (RESOLVED)

- **Rule:** `diag.report.syntax_first` ("the first lexical error of the
  file"), Appendix C locations.
- **Question:** errors are ordered by location, but a single token can
  contain several errors whose primary locations differ (e.g. `"\q` + LF:
  E0124 at the `\`, E0120 at the opening quote, which is earlier).
- **Assumption:** the first error *detected by a left-to-right scan* is the
  one reported, and the lexer stops there. So `"\q…` reports E0124 (the
  escape is seen before the end of the line). This matches every test in
  02-lexical (e.g. `unknown_escape_char`, `u_escape_no_brace`, the
  invalid-UTF-8-in-string tests); the min-location alternative fails them.
- **Resolution:** **RESOLVED** (`lex.literal.order`, `diag.report.lex_token`): a literal's extent is found first, so an unterminated literal is E0120/E0123 at its opening quote whatever it contains; only a terminated literal's contents are scanned left to right; for a character literal the count (E0122) comes last. **w1 must change:** `"\q` + LF is E0120, not E0124 (test `02-lexical/lit_order_string_escape_unterminated`); `'a\q'` is E0124 at the `\`, not E0122 (`lit_order_char_escape_before_count`).

### G3 — backslash at the end of a line inside a literal (RESOLVED)

- **Rule:** `lex.string.unterminated`, `lex.escape.unknown`,
  `lex.char.unterminated`.
- **Question:** `"abc\` followed by LF: an unknown escape `\`+LF (E0124) or
  an unterminated string (E0120)?
- **Assumption:** unterminated (E0120 for strings, E0123 for character
  literals): a line break cannot be escaped.
- **Resolution:** **RESOLVED** (`lex.literal.order` step 1): as assumed — a `\` cannot escape a line break, so the literal is unterminated (E0120 / E0123). Tests `02-lexical/lit_order_string_backslash_eol`, `lit_order_char_backslash_eol`. w1 needs no change.

### G4 — priority among number-literal errors (RESOLVED)

- **Rule:** `lex.int.underscore` (E0110), `lex.int.leading_zero` (E0111),
  `lex.int.digits`/`lex.int.suffix` (E0112), `lex.int.max` (E0113),
  `lex.float.exponent` (E0114). All are at the first byte of the literal,
  so G2's ordering by location does not decide.
- **Question:** which code wins when one literal has several problems
  (`0b12__`, `99999999999999999999_`, `0_1`, `00x`)?
- **Assumption:** E0110, E0112 and E0114 in scan order; then E0111; then
  E0113 (value range is checked last, on a well-formed literal). `0_1` is
  E0111 (the underscore separates digits, so it is not misplaced).
- **Resolution:** **RESOLVED** (`lex.num.order`): one left-to-right scan, first failure wins (E0110/E0112/E0114 by position in the scan), then E0111, then E0113 — as assumed, with these corner cases now pinned: `0b_` is E0110 (an `_` right after the prefix), `1e_5` is E0114 (the exponent needs a digit), `012.5`/`012e3` are valid floats, `012e` is E0114. Tests `02-lexical/num_order_*`. w1 needs no change if it passes those tests.

### G5 — `'ab` without a closing quote: E0122 or E0123 (RESOLVED)

- **Rule:** `lex.char.one` (E0122), `lex.char.unterminated` (E0123).
- **Assumption:** if a closing `'` follows on the same line the literal is
  terminated and has too many characters (E0122); otherwise E0123.
- **Resolution:** **RESOLVED** (`lex.literal.order`): as assumed — no closing `'` on the line → E0123; closed with more than one character → E0122 (after any content error). Test `02-lexical/lit_order_char_two_unterminated` (stage0 reported E0122 and was fixed). w1 needs no change.

### G6 — what counts as a nesting level for `limit.nest.syntax` (RESOLVED)

- **Rule:** `limit.nest.syntax` (E0290, "nesting deeper than 1000").
- **Question:** nesting of what: blocks only, expressions, parentheses, type
  constructors?
- **Assumption:** every recursive descent through an expression, unary or
  type prefix, parenthesis, composite literal, block, function literal or
  struct/enum/union body counts one level; the limit is 1000. (No test
  exercises the limit.)
- **Resolution:** **RESOLVED** (`limit.nest.depth`, `limit.nest.syntax`): the minimum is **256** (not 1000), counted per construct: blocks, parentheses, call argument lists, index/slice brackets, composite literals, struct/enum/union bodies, function literals/types (plus their body block), and operands of prefix operators (incl. type prefixes, `distinct`, `#run`); binary operators add nothing. Implementations may count differently (e.g. per parser recursion) and allow more, but must accept every file of depth ≤ 256 by this definition. Test `00-conformance/nest_syntax_depth` (exactly 256). w1 keeps its limit of 1000 parser levels only if that test passes (each construct must cost w1 at most ~3 levels).

### G7 — type context in enum member values (RESOLVED)

- **Rule:** `syn.type_ctx.where`, `syn.type_ctx.reset`.
- **Question:** the member values of `enum u8 { a = … }` are neither in the
  reset list nor in the set list.
- **Assumption:** they inherit the flag (they are sub-expressions of a type
  expression that are not listed as resetting it).
- **Resolution:** **RESOLVED** (`syn.type_ctx.reset`): enum member values **reset** the flag (like array lengths: every value position inside a type expression is an ordinary expression). **w1 must change:** parse member values with the flag cleared. Test `03-syntax/type_ctx_enum_value` (stage0 inherited and was fixed).

### G8 — `f(),` as an expression statement (RESOLVED)

- **Rule:** `syn.simple.shape`, `stmt.expr.call` (E0210, "an expression
  statement that is not a single call"); `ExprList` allows a trailing comma.
- **Question:** is `f(),` (a one-element expression list with a trailing
  comma) a single call?
- **Assumption:** yes: the trailing comma is part of the list syntax and the
  list has one expression, so `f(),` is accepted. (No test.)
- **Resolution:** **RESOLVED** (`syn.exprlist.trailing`): as assumed — `f(),` is the single call `f()` (note that at the end of a line the `,` continues the statement, so this only arises before `;` or `}`). Test `03-syntax/exprlist_trailing_comma`. w1 needs no change.

### G9 — E0001: every [later] construct, or the first per declaration (RESOLVED)

*Superseded* (milestone M0, simplicity audit D2): `v0.later.report` replaces `v0.later.syntactic`, `v0.later.checked` and `v0.later.order`; the syntactic [later] constructs are reported at the first of each file only.

- **Rule:** `v0.parse.full` ("reports E0001 for each [later] construct").
- **Question:** stage0 reports only the first [later] construct of a
  function (`parallel(p) {…}` followed by `#unchecked {}` in the same body
  gives one E0001); no test has two in one declaration.
- **Assumption:** w1 follows the text: one E0001 per construct, including
  constructs nested in another [later] construct.
- **Resolution:** **RESOLVED** (`v0.later.syntactic`): the syntactic [later] constructs (`parallel`, `#unchecked`, `#insert`, `#system`, `#export`) form a tier of their own: if there is no lexical/syntax error but any file contains one, E0001 is reported at **every** occurrence (several per function, nested ones included) and **nothing else**. Tests `21-v0/later_features` (rewritten: two in one function, nested, and no E0002 without `--lib`). stage0 now does this after parsing. **w1 must change** only in that it must report nothing else when such an E0001 exists (no E0002, no checker errors).

### G10 — E0001 for `switch` on strings, `type_info`, `offset_of` needs the checker (RESOLVED)

- **Rule:** `v0.parse.full`.
- **Note:** not a gap in the spec, but the rule says the parser reports
  them; only the checker can (a string `switch` needs the operand type;
  `type_info`/`offset_of` are predeclared names that a declaration can
  shadow). w1 reports the syntactic ones (`parallel`,
  `#unchecked`, `#insert`, `#system`, `#export`, variadic `#foreign`) after
  parsing and leaves the others to the checker (milestone 6b).
- **Resolution:** **RESOLVED** (`v0.later.checked`): the spec now says so — `switch` on strings, C variadic `#foreign`, `type_info`, `offset_of` are reported by the checker as ordinary errors of their unit (`diag.report.per_unit`). Test `21-v0/later_checked`. w1's plan matches.

### G11 — relative order of E0001 and syntax errors (RESOLVED)

- **Rule:** `diag.report.syntax_first`, `conf.impl.later`.
- **Question:** is E0001 a "syntax error" for the purpose of reporting only
  lexical/syntax errors when there are any?
- **Assumption:** no: E0001 is reported only for a program without lexical
  and syntax errors (as if found by the checker).  E0002 (no `main`) is
  reported together with E0001.
- **Resolution:** **RESOLVED** (`v0.later.order`, `v0.later.syntactic`): E0001 is not a syntax error; with a lexical/syntax error only that is reported (test `21-v0/later_after_syntax`). **w1 must change:** E0002 is *not* reported together with a syntactic E0001 (see G9); it is reported together with checker-found E0001s as usual.

### G12 — position of the automatic semicolon and of end of file (RESOLVED)

- **Rule:** `lex.semi.insert`, Appendix C ("expected X, found Y" at the
  found token).
- **Question:** where is a syntax error reported when the offending token is
  an automatic `;` or the end of the file?
- **Assumption:** an automatic `;` is at the byte just after the last byte of
  the token that caused it (same line); end of file is at offset
  `len(file)`, i.e. after a final LF it is line N+1, column 1. The 03-syntax
  tests that end in an incomplete construct (e.g. `unclosed_block`) pass
  with this.
- **Resolution:** **RESOLVED** (`diag.loc.syntax`, `lex.semi.position`): as assumed; the spec now spells out end of file after a final LF = line N+1, column 1. Tests `03-syntax/eof_after_operator`, `fn_eof`, `unclosed_block`, new `error_at_auto_semicolon`. w1 needs no change.

### G13 — `--diag-format=codes` for a single-file program (RESOLVED)

- **Rule:** `diag.loc.path`.
- **Question:** what is the project directory of `w check dir/f.w`?
- **Assumption:** the file's directory; the display path is the file name.
  (The runner invokes single-file tests that way and expects `NAME.w:…`.)
- **Resolution:** **RESOLVED** (`mod.root.file`, `diag.loc.path`): as assumed; `diag.loc.path` now states that a single-file program's display path is its file name. w1 needs no change.

### G14 — flags with values: `--name=value` and `--name value` (RESOLVED)

- **Rule:** `build.driver.flags`.
- **Assumption:** both spellings are accepted for flags that take a value;
  an unknown flag is a usage error (exit status 2, message on stderr, no
  diagnostic code).
- **Resolution:** **RESOLVED** (`build.driver.flag_order`, new `build.driver.usage`): both spellings, as assumed; a usage error (unknown command/flag, missing or invalid value — including a non-numeric `--ct-steps` —, a value for a flag that takes none such as `--release=1`, missing `<prog>`) writes a message to stderr, no diagnostic code, exit status 2. Tests `20-driver/usage_*`, `flags_value_spaced` (stage0 accepted `--ct-steps x` and was fixed). w1 needs no change if it rejects those.

## Notes (stage0 behaviour reported by w1's author, checked against the spec)

All five are correct behaviour; none is a stage0 bug. Rule IDs and tests:

- **`panic` needs a string-literal format** — correct: Appendix A (`panic(fmt, args…)`, "`fmt` is a string literal") and `builtin.panic.format` → `assert.format.literal` (E0610). Test `16-asserts/panic_message_not_literal`.
- **Named constants are `int` unless given a type** — correct: there are no untyped named constants; `X :: 5` takes the literal's default type. Now stated explicitly as `decl.const.inferred` (tests `06-declarations/const_inferred_int`, `const_typed_u32`). Write `X : u32 : 5`.
- **Keywords cannot be enum member names** — correct: `Member = IDENT`, and an identifier that spells a keyword is that keyword (`lex.ident.keyword`), so it is E0201 at the keyword. Test `03-syntax/enum_member_keyword`.
- **The same import cannot appear in two files of one module** — correct: an import is a module-scope constant visible in every file of the module (`mod.import.decl`), so a second one is a duplicate declaration (`decl.unique.module`, E0302 at the later one in display-path order). Declare each import once per module. Test `11-modules/import_twice_in_module`.
- **std's vec/list only works with zeroable element types** — not so for `std/list`: it works with any element type (it only stores values it is given); now stated as `std.list.any_type`, test `18-library/list_non_zeroable`. What does require zeroable is `mem.make` (`decl.init.alloc`, `requires is_zeroable(T)`) and the compiler's own `vec`, whose zero-filled growth is a design choice of `compiler/src/vec`. Use `mem.make_fill`/`mem.grow` with a fill value for non-zeroable types.

## stage0 bug 001 (fixed)

`compiler/stage0-bugs/001-generic-call-oob` is fixed in stage0 (see its README). The padding constant `PAD_STAGE0_BUG_001` in `compiler/src/vec/vec.w` can be removed, and large files may call std generics directly again; `make check-asan` keeps guarding.

## Pending w1 changes

Done in milestone 6b step 0 (commit 5935586): w1 follows G2, G7, G9 and
G11, `known-failures-parse.txt` is empty, and the new lexical/syntax tests
are in `conformance-scope.txt`.

## Milestone 6b (checker core)

Statuses as above; **open** unless a test is named. G15–G24 were resolved by the maintenance pass after milestone 6b.

### G15 — default type of mixed untyped constant expressions (RESOLVED)
§6 (untyped constants) gives each literal class a default type, but not the
class of a binary expression mixing classes, e.g. `x := 'a' + 1` or
`x := 1 + 2.0`. **Assumption:** the larger class wins, char < int < float,
and the result defaults like a literal of that class. The left operand of a
shift has the class of its own literal; it gets the expected type by the
general rule, not the shift count's type.

**Resolution:** **RESOLVED** (`expr.untyped.class`, `expr.untyped.mixed`, `expr.expected.shift`): the class is the largest of the literals' (CHAR < INT < FLOAT) and gives the default type, but the expression takes an expected type only if *every* literal may take it (so `x : f64 = 'a' + 1` takes `int` and is E0450); a FLOAT expression containing a CHAR is E0445 at its first token; the operands of a shift give no expected type to each other (an untyped left operand takes the shift's expected type, an untyped count `int`). Tests `07-expressions/untyped_class_*`, `untyped_mixed_float_char`, `untyped_shift_*`. w1 changed (E0445 instead of E0440 at the CHAR; shift operands).

### G16 — exactness of untyped float constants (RESOLVED)
§6 says untyped float constants are "exact" but does not say how exact
(rational? at least f64?). **Assumption:** w1 folds float constants in f64
and parses literals with an approximate decimal-to-binary conversion (may be
off by one ulp from the correctly rounded value). E0440 for a float that
does not fit f32 compares against the f32 range only. To settle: say float
constants are evaluated in f64, correctly rounded, and add a test.

**Resolution:** **RESOLVED** (`expr.untyped.float_value`, `lex.float.round`): no exact float constants — a FLOAT literal is its decimal value correctly rounded once, directly to the type it takes (not via f64), operations are IEEE operations in that type, and a literal that rounds to an infinity is E0440 (underflow is not an error). Tests `07-expressions/untyped_float_round`, `untyped_float_overflow`. stage0 (`src/fltparse.c`) and w1 (`check/floatlit.w`) now convert exactly.

### G17 — expected type through unary `-` and `~` (RESOLVED)
§6.3 passes the expected type into binary operators with untyped operands but
does not mention unary operators. **Assumption:** `-x` and `~x` pass their
expected type to `x`, so `a : u8 = ~0` is 255 and `a : i8 = -128` fits.

**Resolution:** **RESOLVED** (`expr.untyped.def`, `expr.expected.positions`, `expr.untyped.fit`): as assumed — `~` joins `-` in untyped literal expressions and both pass the expected type to their operand; `~` is an operation in the type taken (so `~256` in `u8` is E0440 at `256`, `~1.0` / `~'a'` E0446 at `~`). Tests `07-expressions/untyped_complement*`, `untyped_neg_operation` (a `-` that is not a sign is an operation: E0446 on unsigned, E0441 on overflow, `expr.untyped.neg_op`; stage0 changed). w1 changed (`~` is untyped).

### G18 — location of E0485 for a type used as a value (RESOLVED)
`type.type.no_runtime` places E0485 for a variable "at its name", but
`05-types/expr_type_at_runtime` expects `t := int` at the value (5:10, not
5:5). Relatedly `07-expressions/decl_type_as_value` expects `return int` to
be E0450 (a type where a value of type `int` is expected), not E0485. w1
follows the tests: E0485 at the value of an inferred declaration.

**Resolution:** **RESOLVED** (`type.type.no_runtime`, `type.type.mismatch`): the tests were right and the spec text is changed — E0485 is at the written type expression of a variable, field, element or result, and at the initialiser of a variable whose type is inferred (`t := int`); a `type` value where another type is required is E0450, not E0485. New tests `05-types/type_runtime_var_written` (w1 changed: `t : type = int` at `type`, not at `t`), `05-types/type_value_mismatch`.

### G19 — `requires audit` clauses and constant-argument checking (RESOLVED)
E0608 (§10, a requires clause that is false for constant arguments is a
compile error) does not say whether audit clauses take part.
`09-functions/contract_audit_on` expects no E0608 from an audit clause even
with audits on. **Assumption:** audit clauses are never evaluated at compile
time.

**Resolution:** **RESOLVED** (`fn.requires.ct_audit`): as assumed, and also for compile-time clauses on `$` parameters — `requires audit` clauses are never evaluated at compile time; they are checked only at run time with audits on. Tests `09-functions/contract_audit_ct_param`, `contract_audit_const_off` (stage0 changed for `$` clauses).

### G20 — constant-argument requires clauses that call functions (RESOLVED)
E0608 needs the clause evaluated at compile time; when it calls a (pure)
function that needs compile-time execution, the spec does not say whether
the compiler must run it. **Assumption (6b):** such clauses are left to the
runtime check without a diagnostic; 6c may evaluate them with the
interpreter. To settle: say which clauses must be decided at compile time.

**Resolution:** **RESOLVED** (`fn.requires.const_calls`): a constant-argument clause is evaluated by compile-time execution, calls of (pure) functions included; only `fn.requires.const_limit` leaves it to run time. Test `09-functions/requires_const_call`. w1 6b now reports X0900 for such a clause instead of skipping it silently (so `fmt.print` calls with listed arguments get X0900, and four tests left the 6b scope).

### G21 — exhaustiveness of a `switch` whose operand has an error type (RESOLVED)
After an error in the operand, §0.4 suppresses cascades but E0513 (missing
return) could still follow from a non-exhaustive switch. **Assumption:** a
switch over an erroneous or unknown operand counts as exhaustive.

**Resolution:** **RESOLVED** (`stmt.switch.error_operand`): as assumed — a switch whose operand has an error counts as exhaustive and its cases are not checked against the operand (no E0513/E0514/E0515/E0516). Test `08-statements/switch_error_operand`.

### G22 — a project module named `main` (RESOLVED)
§11 calls the root module of a program "main" in diagnostics and
`type_name`, but a project may also have a directory `main/`.
**Assumption:** the root module's path is `main`; an imported project module
`main` gets the same display path. To settle: forbid the module name `main`,
or name the root differently.

**Resolution:** **RESOLVED** (`mod.import.main`): the import path `main` is reserved for the root module and is E0318 (paths below it, `main/x`, are ordinary). Tests `11-modules/import_main`, `import_main_sub`. w1 changed.

### G23 — E0309 position for a type whose layout is needed while it is defined (RESOLVED)
For `S :: struct { a: [size_of(S)]u8 }` the cycle goes through a builtin
call, not a declaration reference. **Assumption:** E0309 at the first
declaration of the cycle in (display path, position) order, like a
declaration cycle; here at `S`.

**Resolution:** **RESOLVED** (`decl.order.cycle_uses`): as assumed — a cycle through `size_of`/`align_of`, a composite literal or a field selection is a declaration cycle, E0309 at the first declaration. Tests `06-declarations/cycle_size_of`, `cycle_align_of_pair`, `cycle_composite_field` (w1 changed: a field selection on a struct being defined was E0453).

### G24 — order of E0904 against argument errors (RESOLVED)
`13-comptime/fn_foreign_at_compile_time` expects E0904 at a call of a
foreign function in a constant initialiser. When an argument has its own
error, the spec does not say which comes first. **Assumption:** E0904 is
checked before the arguments (it is the call's own error).

**Resolution:** **RESOLVED** (`expr.call.order`): a call is checked as callee, then its own argument-independent conditions (E0459/E0464, E0603, E0904, E0701), then the arguments, then E0461 (for generic calls the arguments come first, during inference). Tests `13-comptime/call_order_foreign_args`, `09-functions/call_order_unsafe_args`, `call_order_pure_value`. w1 changed (E0701 and E0603 were after the arguments).

### G25 — temporary diagnostics for unimplemented features (w1 only, REMOVED)
Not a spec gap. w1 6b reported X0800 (needs generic instantiation) and X0900
(needs compile-time execution) at the first such construct of a unit that
had no real error; `--partial` turned them off. **Removed in milestone
6c-2**, which implements both: there are no X codes, no `--partial` and no
`W1_RUN_PAST_X` any more.

## Milestone 6c-1 (IR, lowering, interpreter, `w run`, `w test`)

### G26 — type ids of types that only reach `from_any` / `any_is` (RESOLVED)
`generic.any.ids` numbers "all types that reach `type_id`/`to_any`/`..any`/type
switches". A type used only as `from_any(T, a)` or `any_is(a, T)` is not in
that list, yet the check compares against `type_id(T)`, and the `any type`
trap message names it (`any holds string, not i64`, test
`17-traps/any_type`). **Assumption:** the types of `from_any` and `any_is`
also get ids (they are in the sorted set), so adding such a use can shift
the ids of other types. Alternative: give them no id and let the check fail
by construction, naming the type from the instruction instead.
**Resolution:** **RESOLVED** (`generic.any.ids`): as assumed — `from_any` and `any_is` types get ids too (stage0 already did). Test `12-generics/any_ids_from_is`.

### G27 — the representation of `f32` constants in the IR (RESOLVED)
ir.md §4.1 says `const` holds "consts[a] (scalar types)" and `blob` holds
"the blob's bytes", but not how an `f32` constant is stored. The checker's
values hold floats as f64. **Assumption:** constants and blobs use the
target representation: an `f32` constant is its 32-bit pattern (in the low
half of the `u64` constant), an `f64` its 64-bit pattern; the dump prints
the pattern in hex.
**Resolution:** **RESOLVED** (ir.md §4.1, informative): a float constant is the value of its type; its encoding and the `dump-ir` format are each implementation's own (stage0: `double` / shortest decimal, w1: bit pattern / hex). Nothing observable, so no spec rule and no test.

### G28 — the frame header pool of ir.md §7.1 is smaller than the call limit (RESOLVED)
ir.md §7.1 gives the frame region a 1 MiB header pool (65 536 headers) with
"`slot[depth]` → header", but frames may nest 100 000 deep (`limit.rt.calls`,
§7.2), so a recursion of boxed frames deeper than 65 536 would hit
`frame region` before `stack overflow`. **Assumption:** w1 uses a 2 MiB pool
(131 072 headers: one slot per possible depth plus spares that replace
retired headers). The difference is only in which resource trap fires,
which is implementation-defined (`trap.msg.impl_defined`).
**Resolution:** **RESOLVED** (ir.md §7.1; spec `limit.rt.frames`, `trap.msg.impl_defined`): the pool size is implementation-defined; it must allow the 65 536 boxed frames of `limit.rt.frames`. w1's 2 MiB pool conforms. Untestable beyond the existing limits.

### G29 — interpreter-only trap kinds (RESOLVED)
ir.md §7.3 lists `invalid access`, `unsupported` and `step limit` as kinds
only the interpreter produces. w1 also reports `internal error` (an
`unreachable` instruction executed, or an IR instruction the interpreter
does not know: always a w1 bug) and uses `unsupported` for a function
whose body w1 cannot lower yet (generic calls, comptime-dependent values):
the function becomes one `trap` instruction, so the trap fires only if it
is called. **Assumption:** these kinds are outside spec §17.1 like the
ir.md ones; conforming programs never see them once 6c-2 is done.
**6c-2:** done — no function of a valid conformance program lowers to the
`unsupported` trap; `unsupported` remains for a `#foreign` function outside
the interpreter's host table (called at run time) and as an internal-error
guard.
**Resolution:** **RESOLVED** (`trap.kinds.only`, `build.driver.run_foreign`, `trap.kinds.ub`; ir.md §7.3): no trap kinds beyond §17.1 except UB traps and `#foreign` calls an interpreting `w run` does not support (implementation-defined kind, e.g. `unsupported`); `internal error` is an implementation defect, not a kind. Both rules are in `untestable.txt`.

## Milestone 6c-2 (generics, compile-time execution)

### G30 — canonical form of compile-time arguments other than types, integers, bool, strings and enums (RESOLVED)
`type.name.canonical` (and through it `fn.name.display`) formats the
arguments of an instantiation "types by canonical name, integers in
decimal, `bool` as `true`/`false`, strings as a double-quoted literal, enum
values as `Type.member`", but a `$` parameter may also have a float, rune,
`Error`, function, optional, union, array or struct type
(`generic.param.ct_type`: anything materialisable). The escapes of the
quoted string are not given either. **Assumption:** floats in the shortest
round-trip form of `trap.format.float` (`1.5`), runes as a quoted
character literal (`'x'`), errors as the error's qualified name
(`main.Oops`), functions by display name, `none`, optionals by their
payload, unions as `Type.variant(payload)`, arrays and structs as
`Type.{a, b}`; in strings `"`, `\`, newline and tab are escaped (`\"`,
`\\`, `\n`, `\t`). (stage0 writes runes as `U+0078`.)
**Resolution:** **RESOLVED** (`type.name.ct_value`, used by `type.name.canonical` and `fn.name.display`): mostly as assumed — floats by `trap.format.float`, runes `'x'` and strings `"…"` with `\\`, the quote, `\n`, `\r`, `\t` escaped and other control bytes as `\xHH` (lowercase), `Type.member`, errors by `error_name`, functions by display name, `none`/payload, `Type.variant(payload)`, arrays `[2]i64.{1, 2}`; **structs with named fields** `main.S.{a = 1, b = true}`; zero values written out. **w1 changed:** named struct fields, zero aggregates (`S.{}`) expanded, control bytes and CR escaped, non-ASCII string bytes kept (were `?`). stage0 changed: runes (were `U+0078`), functions (were `fn main.f`), aggregate/union type prefixes. Tests `12-generics/canonical_ct_values`, `canonical_ct_values_display`.

### G31 — what `limit.ct.steps` counts (RESOLVED)
`limit.ct.steps` counts "IR instructions executed by one compile-time
evaluation". w1's interpreter (6c-1) charges its budget per control
transfer (jump, branch, call), not per instruction, to keep the check out
of the straight-line paths. **Assumption:** the limit only has to bound
non-terminating evaluations, and every non-terminating evaluation makes
unboundedly many control transfers; `--ct-steps=N` therefore bounds the
number of jumps, branches and calls (at most N; the default 10⁹ is ≥ 10⁹
instructions as required). Tests use limits far from the boundary
(`13-comptime/ct_trap`).
**Resolution:** **RESOLVED** (`limit.ct.step_count`): steps are implementation-defined, but every call and loop iteration counts at least one and an evaluation counts at most one per executed operation; w1's count of jumps, branches and calls conforms (stage0 counts instructions). `13-comptime/ct_trap` now also names `limit.ct.step_count`.

### G32 — the canonical name of a type-function result that the instantiation did not create (RESOLVED)
`type.name.canonical` names "the result of a type-function instantiation"
after the instantiation. A type function may also return a structural type
(`fn($T: type) -> type { return [2]T }`) or a nominal type that existed
before (`return int`, or a module-scope struct). **Assumption:** only a
nominal type (struct, enum, union, distinct) created while the
instantiation's body was checked is renamed; any other result keeps its
own canonical name (`[2]i64`, `i64`). The type → instantiation map used to
match `F(P…)` patterns (`generic.infer.order`) is built from the renamed
types only, so a parameter pattern `F($T)` matches only arguments whose
type was created by `F`.
**Resolution:** **RESOLVED** (`generic.typefn.created`, `type.name.canonical`, `generic.infer.order`): as assumed — only a nominal type created by the instantiation's own body (also when it is a block-scope constant of the body) is named after it and matched by `F($T)`; both compilers already agreed. Tests `12-generics/typefn_result_name`, `infer_pattern_not_created`.

### G33 — E0903 (`limit.ct.heap`) is not reachable in v0 (RESOLVED)
`limit.ct.heap` bounds "memory allocated by one compile-time evaluation"
(E0903), but in v0 compile-time code can only allocate through an
allocator it is passed, and the only source of an allocator is a `System`
— which compile-time code reaches only through `#system` ([later]).
**Assumption:** w1 has no compile-time heap and never reports E0903 (also
listed in `tests/conformance/untestable.txt`); a user allocator over static
memory is ordinary code under the step limit.
**Resolution:** **RESOLVED** (`limit.ct.heap_what`): the limit counts only memory obtained from the compiler (the [later] compile-time `System`), so E0903 cannot occur in v0; a user allocator over a buffer is ordinary code under the step limit. Listed in `untestable.txt`.

### G34 — the unit and location of E0907 for a symbol cycle through an evaluation (RESOLVED)
`ct.cycle` places E0907 at the evaluated expression when the evaluation
"needs a function whose checking depends on the result of that
evaluation". Two shapes reach it: the evaluation calls a function whose
body is being checked (on-demand checking finds it busy), or checking
the needed function's body needs a constant whose initialiser is the
evaluation itself (a declaration cycle through the evaluation). **Assumption:** both are
E0907 at the first token of the evaluated expression, in the unit of the
evaluation, and the declarations of the cycle get no E0309; the needed
function's own unit reports nothing more (`13-comptime/ct_cycle`).
**Resolution:** **RESOLVED** (`ct.cycle`, `ct.cycle.report`): E0907 (never E0309) once per cycle, at the expression of the cycle's **first compile-time evaluation in (display path, position) order** — an initialiser that is only folded (`A :: B + 1`) is not an evaluation — located like E0901 (for `#run`, its operand), in that expression's unit; no other unit of the cycle reports. **w1 changed:** with two evaluations on a cycle it reported the innermost (now the first in source order, `report_cycle`). **stage0 changed:** it reported the initialiser of the first constant on the cycle (even a folded one, and `#run` itself instead of its operand). Tests `13-comptime/ct_cycle_run_operand`, `ct_cycle_through_const`, `ct_cycle_in_body`, `ct_cycle_two_evals`.

## Maintenance pass after milestone 6c-2

### Operator and operand errors in one unit (RESOLVED)

`-(255 + 1)` in `u8` has two errors: E0441 in the operand and E0446 for
`-` on an unsigned type; which is the unit's first was unspecified.
**Resolution:** **RESOLVED** (`expr.op.order`): operands (with their folding
and literal fit) are checked before the operator's own conditions, so the
operand's error comes first; stage0 and w1 already did this. Test
`07-expressions/op_order_operand_first`.

## Milestone 6d (the C target)

### G35 — `w build` without `--target=c` when the compiler cannot run a C compiler (RESOLVED)

stage0's `w build` without `--target=c` writes the C file and runs `$CC`
on it (`--cc=CC`). w1 runs on the W `System` (§18.1), which has no way to
start a process, so it cannot compile the C itself. **Assumption:** `w1
build` requires `--target=c` and otherwise fails with a usage-style error
(exit status 2, nothing written); `--cc` is accepted and ignored. The
default output is `NAME.c` next to the working directory, `NAME` the
program directory's or file's name without `.w`. A native target (later)
removes the gap.
**Resolution:** **RESOLVED** (`build.driver.target_default`): `--target=c` is
supported by every v0 implementation and only writes the C file; without
`--target` an implementation builds an executable if it can (stage0 runs
`$CC`), and one that cannot (w1) reports a usage error — exactly w1's
assumption. The default `-o` path is implementation-defined. No change to
either compiler; covered by `14-memory/c_hello` (`--target=c`); what happens
without `--target` is implementation-defined by design.

### G36 — `min`/`max` of floats with NaN or signed zeros (RESOLVED)

§21 lists `min(a, b)`, `max(a, b)` for floats but does not say what they
return for a NaN operand or for `-0.0` vs `0.0`, and stage0's interpreter
and its C target disagree on the zeros. **Assumption:** `min(a, b)` is `a
< b ? a : b` and `max(a, b)` is `a > b ? a : b` in IEEE comparison (so a
NaN in `a` yields `b`, a NaN in `b` yields `b`, and equal zeros yield
`b`), in w1's interpreter (it uses W's own `min`) and C target alike.
**Resolution:** **RESOLVED** (`builtin.minmax.float`), differently from the
assumption: the result is always an operand, bit for bit; a NaN operand is
the result (`a` if both are NaN), otherwise the smaller (larger) value with
`-0.0` below `0.0`. So `min`/`max` are commutative up to which NaN is
returned, and identical in constant folding, interpreters and the C target.
**stage0 changed:** its constant folding returned `a` on equal operands while
its interpreter and C target returned `b` (that was the disagreement on
zeros); all three now use one rule (`flt_minmax_a` in `value.c`, `w_fmin`/
`w_fmax` in the runtime). **w1 changed:** constant folding
(`check.float_minmax_first`) and the C target (`w_fmin`/`w_fmax` in
`rt/body.c`); the interpreter uses W's own `min`/`max`, so it follows from
the compiler that built w1. Test `A-builtins/minmax_float` (run time and
compile time, `f64` and `f32`, NaN payloads).

### G37 — correct rounding of `f32` values in the float format on a C89-only host (RESOLVED)

`trap.format.float` needs "the candidate correctly rounded to the float's
width" for `f32`. C89 has only `strtod`; rounding its double result to
`float` can double-round. **Assumption:** the runtime uses `strtof`
(POSIX/C99) unless compiled with `-DW_NO_POSIX`, and then accepts the
double-rounded read-back; no conformance test distinguishes them.
**Resolution:** **RESOLVED** (`trap.format.float.exact`): the text depends only
on the value and its width, candidates are rounded directly to `f32`, and an
implementation must not depend on the host C library for it. An exhaustive
search over all positive finite `f32` values found 120 midpoints between
adjacent `f32` values whose nearest 9-digit decimal lies within half an
`f64` ulp of the midpoint without being equal to it (the only places where
reading back through `f64` can differ); for exactly one value, `0x15ae43fe`,
the shortest form changes: `7.038531e-26` reads back as it via `f64` but is
correctly rounded to `0x15ae43fd`, so the right text is `7.0385313e-26`.
**w1 changed:**
the C runtime's formatter (`w_fmt_float` in `rt/body.c`) no longer uses
`sprintf`/`strtod`/`strtof` or the byte order: it computes the value and its
rounding interval exactly in base-10⁴ bignums (`unsigned long` arithmetic,
C89) and picks the first n-digit rounding inside the interval, as stage0's
`fltfmt.c` (Steele–White digit generation) already did. Test
`17-traps/format_float32_near_midpoint` pins that value and others next to
such midpoints (w1 built with `-DW_NO_POSIX` failed it before). Found on the way: w1's runtime did not compile with
`-DW_NO_POSIX -Werror` (unused `w_call_alloc`/`w_name_cmp`) and could not list
directories, so a w1 built that way could not load modules; `fs.list_dir`
now runs `ls -1a DIR/.` through `system()` when built with `-DW_NO_POSIX`
(as stage0's runtime does).

## Milestone 6e (bootstrap)

### G38 — expected type for untyped arguments of `min`, `max` (and `abs`) (RESOLVED)

`x : u8 = min(3, 4)`, `E : u8 : max(1, 2)` and `D : f32 : min(0.5, 0.25)`:
stage0 accepts them (the expected type reaches the untyped arguments),
w1 reports E0450 (the arguments take their default types `i64`/`f64`, as
`expr.expected.positions` lists no builtin arguments). No conformance test
covers it. **Assumption (w1):** builtin arguments are not expected-type
positions. Found while writing `A-builtins/minmax_float`, which avoids the
question; to be settled in the spec (either add the arguments of `min`,
`max`, `abs` to `expr.expected.positions`, or say that they are not, and
fix stage0).
- **Resolution:** **RESOLVED** (`builtin.minmax.expected`, milestone 7a): the
  expected type of the call reaches the untyped arguments, as for a binary
  operator. `min`, `max` and `abs` return their argument type, so this is
  the same rule that already makes `x : u8 = 200 + 50` a `u8` sum, and the
  order of typing is the binary operators' (a typed second argument types an
  untyped first one; otherwise the first argument is typed with the call's
  expected type and passes its type on). An expected type an argument cannot
  take is ignored (`expr.untyped.default`), so `max(1, 2.5)` without one is
  still E0467. stage0 already behaved so; w1 now passes the expected type to
  the first argument of `min`/`max` (it did for `abs`). Tests:
  `A-builtins/minmax_expected`, `minmax_expected_fit`, `minmax_expected_mixed`.
