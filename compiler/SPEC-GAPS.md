# Spec gaps found while writing w1

w1 is written from `docs/spec.md` and the conformance suite alone (stage0's
sources are not consulted). This file records every place where the two
did not determine what w1 has to do: the question, and the assumption w1
makes. Where a conformance test settles the question, the test is named.
Each entry should become either a spec sentence or a conformance test.

Status: **open** = not settled by spec or tests; **test** = settled by a
conformance test but not by the spec text; **conflict** = the spec text and a
test disagree (w1 follows the test).

## Milestone 6a (lexer, parser, diagnostics, driver)

### G1 — E0220 location: `fn` token, not the first contract keyword (conflict)

- **Rule:** `syn.fn.contract_body` / Appendix C row E0220 ("contracts
  without a body … at the first contract keyword").
- **Question:** the tests `03-syntax/contracts_without_body` and
  `03-syntax/contract_then_explicit_semicolon` expect E0220 at the column of
  the `fn` keyword (the `unsafe` keyword for `unsafe fn`), not at
  `requires`/`ensures`.
- **Assumption:** w1 follows the tests: E0220 at the first token of the
  function signature.

### G2 — which lexical error is "first" when one token has several (open)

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

### G3 — backslash at the end of a line inside a literal (open)

- **Rule:** `lex.string.unterminated`, `lex.escape.unknown`,
  `lex.char.unterminated`.
- **Question:** `"abc\` followed by LF: an unknown escape `\`+LF (E0124) or
  an unterminated string (E0120)?
- **Assumption:** unterminated (E0120 for strings, E0123 for character
  literals): a line break cannot be escaped.

### G4 — priority among number-literal errors (open)

- **Rule:** `lex.int.underscore` (E0110), `lex.int.leading_zero` (E0111),
  `lex.int.digits`/`lex.int.suffix` (E0112), `lex.int.max` (E0113),
  `lex.float.exponent` (E0114). All are at the first byte of the literal,
  so G2's ordering by location does not decide.
- **Question:** which code wins when one literal has several problems
  (`0b12__`, `99999999999999999999_`, `0_1`, `00x`)?
- **Assumption:** E0110, E0112 and E0114 in scan order; then E0111; then
  E0113 (value range is checked last, on a well-formed literal). `0_1` is
  E0111 (the underscore separates digits, so it is not misplaced).

### G5 — `'ab` without a closing quote: E0122 or E0123 (open)

- **Rule:** `lex.char.one` (E0122), `lex.char.unterminated` (E0123).
- **Assumption:** if a closing `'` follows on the same line the literal is
  terminated and has too many characters (E0122); otherwise E0123.

### G6 — what counts as a nesting level for `limit.nest.syntax` (open)

- **Rule:** `limit.nest.syntax` (E0290, "nesting deeper than 1000").
- **Question:** nesting of what: blocks only, expressions, parentheses, type
  constructors?
- **Assumption:** every recursive descent through an expression, unary or
  type prefix, parenthesis, composite literal, block, function literal or
  struct/enum/union body counts one level; the limit is 1000. (No test
  exercises the limit.)

### G7 — type context in enum member values (open)

- **Rule:** `syn.type_ctx.where`, `syn.type_ctx.reset`.
- **Question:** the member values of `enum u8 { a = … }` are neither in the
  reset list nor in the set list.
- **Assumption:** they inherit the flag (they are sub-expressions of a type
  expression that are not listed as resetting it).

### G8 — `f(),` as an expression statement (open)

- **Rule:** `syn.simple.shape`, `stmt.expr.call` (E0210, "an expression
  statement that is not a single call"); `ExprList` allows a trailing comma.
- **Question:** is `f(),` (a one-element expression list with a trailing
  comma) a single call?
- **Assumption:** yes: the trailing comma is part of the list syntax and the
  list has one expression, so `f(),` is accepted. (No test.)

### G9 — E0001: every [later] construct, or the first per declaration (open)

- **Rule:** `v0.parse.full` ("reports E0001 for each [later] construct").
- **Question:** stage0 reports only the first [later] construct of a
  function (`parallel(p) {…}` followed by `#unchecked {}` in the same body
  gives one E0001); no test has two in one declaration.
- **Assumption:** w1 follows the text: one E0001 per construct, including
  constructs nested in another [later] construct.

### G10 — E0001 for `switch` on strings, `type_info`, `offset_of` needs the checker

- **Rule:** `v0.parse.full`.
- **Note:** not a gap in the spec, but the rule says the parser reports
  them; only the checker can (a string `switch` needs the operand type;
  `type_info`/`offset_of` are predeclared names that a declaration can
  shadow). w1 reports the syntactic ones (`parallel`,
  `#unchecked`, `#insert`, `#system`, `#export`, variadic `#foreign`) after
  parsing and leaves the others to the checker (milestone 6b).

### G11 — relative order of E0001 and syntax errors (open)

- **Rule:** `diag.report.syntax_first`, `conf.impl.later`.
- **Question:** is E0001 a "syntax error" for the purpose of reporting only
  lexical/syntax errors when there are any?
- **Assumption:** no: E0001 is reported only for a program without lexical
  and syntax errors (as if found by the checker).  E0002 (no `main`) is
  reported together with E0001.

### G12 — position of the automatic semicolon and of end of file (open)

- **Rule:** `lex.semi.insert`, Appendix C ("expected X, found Y" at the
  found token).
- **Question:** where is a syntax error reported when the offending token is
  an automatic `;` or the end of the file?
- **Assumption:** an automatic `;` is at the byte just after the last byte of
  the token that caused it (same line); end of file is at offset
  `len(file)`, i.e. after a final LF it is line N+1, column 1. The 03-syntax
  tests that end in an incomplete construct (e.g. `unclosed_block`) pass
  with this.

### G13 — `--diag-format=codes` for a single-file program (test)

- **Rule:** `diag.loc.path`.
- **Question:** what is the project directory of `w check dir/f.w`?
- **Assumption:** the file's directory; the display path is the file name.
  (The runner invokes single-file tests that way and expects `NAME.w:…`.)

### G14 — flags with values: `--name=value` and `--name value` (open)

- **Rule:** `build.driver.flags`.
- **Assumption:** both spellings are accepted for flags that take a value;
  an unknown flag is a usage error (exit status 2, message on stderr, no
  diagnostic code).
