# The W Programming Language — Specification

Version 0.2 (draft). This document is **normative**: it states what every conforming implementation must do (§0.2). Rationale, the decision log and implementation advice are in `design.md` (informative); the intermediate representation of the reference compiler is described in `ir.md` (informative). Where those documents and this one disagree, this one wins.

## 0. Conventions and conformance

### 0.1 Conventions

- **[later]** marks a feature that is specified but not yet implemented by the reference compiler (w1); everything else is required of every conforming implementation. A [later] tag on a section heading applies to the whole section.
- "**error**" (or "it is an error") means a compile-time error: the implementation must reject the program with a diagnostic (§0.4). Each error condition names its diagnostic code, e.g. (E0301).
- "**traps**" means a runtime trap (§17): the program writes a trap report and terminates. At compile time (§13) a trap is a compile error.
- "**comptime**" = compile time. "**comptime-known**" is defined in §13.2.
- Grammar uses EBNF: `=` defines, `|` alternates, `[ x ]` optional, `{ x }` zero or more, `( )` groups, `"x"` is a literal token, UPPERCASE names are token classes.
- All sizes are in bytes. All targets are 64-bit little-endian (§14.11).
- Text marked *Note:* is informative; everything else is normative.

Contents: 0 Conventions and conformance · 1 Overview · 2 Lexical structure · 3 Grammar · 4 Operators · 5 Types · 6 Declarations and scope · 7 Expressions · 8 Statements · 9 Functions and contracts · 10 Errors · 11 Modules · 12 Generics · 13 Compile-time execution · 14 Memory and safety · 15 Concurrency · 16 Asserts · 17 Traps · 18 Program entry and core library · 19 Tests · 20 Build modes and the driver · 21 [later] features · 22 Examples · 23 Instrumentation and profiling · 24 Code as data · Appendix A: builtins · Appendix B: LL(1) notes · Appendix C: diagnostic codes · Appendix D: rule-ID areas · Appendix E: retired identifiers

### 0.2 Conformance

- [conf.impl.accept] A conforming implementation accepts every valid program that uses no [later] feature it leaves out (`conf.impl.later`).
- [conf.impl.reject] It rejects every invalid program, reporting the diagnostic code and primary location that this specification gives for the error, under the reporting rules of §0.4.
- [conf.impl.behaviour] For every accepted program it produces the observable behaviour of §7.12, identically on every backend it provides (interpreter, `c` target, native targets) and at every optimisation level.
- [conf.impl.later] An implementation may leave out [later] features. It rejects every program that uses one it leaves out, with E0001 (`conf.later.report`), and it must still parse the whole grammar (`conf.parse.full`).
- [conf.parse.full] An implementation parses the **whole** grammar of §3, including the [later] productions and their shape checks, and reports its lexical and syntax errors (`diag.report.syntax_first`).
- [conf.later.report] A [later] construct that the implementation does not implement is reported with E0001 at its first token:
  - The constructs recognised from the syntax alone — `parallel` statements (loops and task blocks), `#unchecked`, `#system` and `#export` — are reported before checking: if no file of the program has a lexical or syntax error but some file contains one of them, the implementation reports, for each such file, E0001 at the first of them in the file, and nothing else.
  - The others — `switch` on strings and C variadic `#foreign` declarations — can only be recognised by the checker. For them E0001 is an ordinary error of the unit containing the construct (`diag.report.per_unit`).
  - An unsupported driver flag (`--instrument=functions`, `--profile=sample`, `--profile-compiler`) is E0001 before the program is read, and nothing else is done (exit status 1, `diag.report.status`). It has no location: in `--diag-format=codes` its line is `E0001` alone.
- [conf.impl.std] Conformance is defined together with the standard library sources shipped with this specification (`std/`): a conforming implementation compiles those sources as the `std` package, and source locations inside `std` in trap reports refer to them. §18.0 says which functions' bodies the implementation supplies and which modules and declarations are its own. The library's API and contracts are given in §18.
- [conf.impl.driver] A conforming implementation provides the driver commands and flags of §20.2 that conformance testing uses.
- Informative parts: `design.md`, `ir.md`, every *Note:*, the human-readable text of diagnostics, the timing and layout of profiling output beyond §23.6, and anything this document explicitly calls implementation-defined.
- *Note:* **Writing another implementation.** This document, the conformance suite (`tests/conformance`) and the library sources (`std/`, apart from the reference compiler's runtime, §18.0) are what an implementation must match; `design.md`, `ir.md` and the library reference `docs/std` are background. The rest belongs to the reference compiler w1 and is no model for another implementation: its sources (`compiler/`), its runtime `std/rt` (with its C half `std/rt/c`) and `std/rt/report`, and `bootstrap/w1.c`, w1 translated to one C89 file. `cc -std=c89 -O2 -o w1 bootstrap/w1.c -lm` builds a working w1 with only a C compiler (it finds `std/` through `--std DIR`, `$W_STD` or `../../std` from its executable): a reference to compare behaviour with and, for an implementation written in W, the compiler that first builds it. Expected results of the suite are derived from this document; they are not regenerated from the output of w1 or of the new implementation (the runner's `UPDATE=1` is for writing a new test's files, which are then checked against the rules by hand).

### 0.3 Rule identifiers

- [conf.ids.form] Every normative rule carries a stable identifier, written in square brackets at the start of the sentence, bullet or table row that states it (the rule for automatic semicolons, for example, is tagged with `lex.semi.insert` in brackets). An identifier has at least two dot-separated components: an area (Appendix D), usually a topic, and a rule name, each of lower-case letters, digits and `_`. Identifiers are never renumbered or reused; a rule that is removed keeps its identifier retired (Appendix E).
- [conf.ids.pattern] Every identifier in this document matches the regular expression `\[[a-z][a-z0-9_]*(\.[a-z0-9_]+)+\]`, and nothing else in this document outside fenced code blocks matches it. Each identifier appears in brackets exactly once, at its rule; elsewhere a rule is referred to by its identifier in backticks without brackets (`lex.semi.insert`) or by section number. `tools/rule_ids.sh` extracts the list (section, identifier, first sentence).
- [conf.ids.scope] A rule applies to the whole sentence or bullet it starts, including sub-bullets and tables that directly follow it, until the next identifier.
- A conformance test names the identifiers it covers (the convention is defined by the conformance suite).

### 0.4 Diagnostics

**Codes.** Every compile-time error condition has a code `E` followed by four digits, grouped by area (Appendix C). The code and the primary location are normative; the message text is not.

- [diag.code.one] Each error reported is exactly one code from Appendix C. A lint diagnostic (§24.8) has a lint name instead of a code (`lint.report`). Where several codes could describe the same construct, the more specific code (the one whose condition names the construct) applies.
- [diag.loc.primary] Each code specifies its **primary location**: one source position. Unless Appendix C says otherwise, the primary location is the first token of the construct named in the condition. A position is `file:line:column` (§2.1).
- [diag.loc.path] The *display path* of a source file is its path relative to the project directory (§11.1), with `/` separators and no leading `./`; for a file of the standard library it is `std/` followed by the module path and the file name (`std/str/str.w`). For a single-file program (`mod.root.file`) the project directory is the file's directory, so the file's display path is its file name (`w check dir/f.w` reports `f.w:…`). Diagnostics and trap reports use display paths.
- [diag.loc.syntax] For E0201 (unexpected token), the primary location is the first token at which the token sequence stops being a prefix of any syntactically valid file (for an automatic `;`, its position is the end of the line on which it was inserted, i.e. the column just after the last token's last byte (`lex.semi.position`); at end of file, the position just after the last byte of the file — after a final line feed that is line N+1, column 1, where N is the number of line feeds in the file).

**Reporting.** Checking is divided into **units**: each source file (lexing and parsing, including the shape checks of §3.2); each module-scope declaration (including imports and test declarations' headers); each function body (the body of a function literal belongs to the unit that contains the literal); each test body; and each instantiation of a generic function (its body, §12.4; the instantiating call belongs to the caller's unit). Each module-scope macro invocation and each declaration it generates is a unit too, and an expansion in a body belongs to the body's unit (`macro.phase.module`).

- [diag.report.syntax_first] If any file of the program has a lexical or syntax error (codes E01xx, E02xx), the implementation reports, for each such file, exactly one error — its first lexical error in source order if it has one, otherwise its first syntax error — and reports nothing else. [diag.report.lex_token] A token has at most one lexical error, determined by the token's own rules (`lex.num.order`, `lex.literal.order`); the file's first lexical error is that of the first token (or byte outside tokens, e.g. in a comment) that has one, in source order, even when another problem of that token would be located earlier. (Files are those of the root module and of every module reachable through imports whose paths resolve, §11.2.)
- [diag.report.per_unit] Otherwise, for each unit that contains at least one error, the implementation reports the first error in that unit in checking order (a left-to-right, depth-first walk of the unit; for a function: parameters, results, contracts, then the body). [diag.report.soft] It reports the unit's later errors, in checking order, only while every error it has reported for the unit is **soft** — one of E0501, E0502, E0516, E0527, E0608 and E0612, after which the rest of the unit is checked as if the error were absent — and at most 10 errors per unit. (So a unit whose first error is not soft gets exactly one; after two soft errors and a third that is not, nothing more.) It reports no error for a unit that contains none.
- [diag.report.cascade] A unit that is correct in itself but depends on a declaration whose unit has an error (it uses that declaration's type or value) may be left unchecked; no error is reported for it.
- [diag.report.status] When any error is reported the compiler exits with status 1 and produces no program output (no executable, no run).
- *Note:* Conformance tests are written so that no correct unit depends on an erroneous one, and, except for the tests of `diag.report.soft`, so that each erroneous unit contains exactly one error.

**Machine-readable output.**

- [diag.format.codes] With the flag `--diag-format=codes` (accepted by `w check`, `w build`, `w run` and `w test`, §20.2) the compiler writes each diagnostic to standard error as exactly one line `PATH:LINE:COL: CODE` (e.g. `lex/bad.w:3:14: E0124`) and writes nothing else to standard error for diagnostics.
- [diag.format.order] In that format the lines are sorted by display path (byte-wise), then line, then column, then code, and identical lines are written once (a generic's body error reported for several instantiations is one line).
- [diag.lint.format] With `--diag-format=codes`, a lint diagnostic (§24.8), warning or error, is written as one line `PATH:LINE:COL: NAME`, where NAME is its lint name (`tools/lints.Allocates`), and is sorted and deduplicated together with the other lines (`diag.format.order`, comparing NAME where the other lines have CODE).
- [diag.lint.status] A lint diagnostic that is a warning (`lint.severity`) does not change the exit status and does not prevent program output; a lint diagnostic that is an error is an error for `diag.report.status`. `diag.report.per_unit` does not limit lint diagnostics: every report is written.
- [diag.format.human] Without the flag (`--diag-format=human`, the default) the format is implementation-defined; it should include the message, the source line and, for errors inside instantiations, the instantiation chain.

### 0.5 Implementation limits

An implementation may impose limits only where this section allows it, and each limit must be at least the stated minimum. Exceeding a limit is reported with the given code (compile time) or trap (run time). Conformance tests stay within the minimums (at most at them, e.g. `00-conformance/nest_syntax_depth`).

| ID | Limit | Minimum | When exceeded |
|---|---|---|---|
| [limit.nest.syntax] | syntactic nesting depth of a token (`limit.nest.depth`) in one file | 256 | E0290 at the first token, in source order, whose depth exceeds it |
| [limit.nest.type] | depth of nested type definitions being completed at once (a struct whose field type is a struct being defined, …) | 256 | E0490 at the innermost type expression |
| [limit.inst.depth] | nesting of generic instantiations (an instantiation whose body instantiates, …) | 100 | E0890 at the call that exceeds it |
| [limit.ct.steps] | steps (`limit.ct.step_count`) of one compile-time evaluation; configurable with `--ct-steps=N` | default ≥ 10⁹ | E0902 |
| [limit.ct.heap] | memory one compile-time evaluation obtains from the compiler (`limit.ct.heap_what`) | 1 GiB | E0903 |
| [limit.ct.clause] | steps of one constant-argument `requires` evaluation (§9.5) | 10⁵ | the check is left to run time (not an error) |
| [limit.rt.calls] | nested calls on one thread | 10 000 | trap `stack overflow` |
| [limit.rt.frames] | box bytes / nested invocations with boxed locals on one thread (§14.6); box bytes are the total size of the boxed locals of the invocations in progress, each invocation's total rounded up to a multiple of 16 | 64 MiB / 10 000 | trap `frame region` |
| [limit.lit.int] | value of an integer literal | 2⁶⁴ − 1 (exactly: larger literals are errors, E0113) | E0113 |
| [limit.macro.depth] | nesting of macro expansions within one expansion chain (an invocation in the result of an expansion, …; §24.4) | 64 | E0990 at the invocation that exceeds it |
| [limit.macro.nodes] | syntax-tree nodes in the result of one expansion (§24.4) | 2²⁰ | E0991 at the invocation |

- [limit.nest.depth] The **nesting depth** of a token is the number of the following constructs that contain it: a block `{ … }` (of any statement, function body or test); a parenthesised expression `( … )`; a call's argument list `( … )`; an index or slice `[ … ]`; a composite literal `.{ … }`; a `struct`, `enum` or `union` body; a macro invocation's argument list `( … )`; a `Quote`'s `( … )` or `{ … }` and an `Unquote` `$( … )`; a function literal or function type (its parameters, results, contracts and body, the body block counting once more as a block); and the operand of a prefix operator (`-` `!` `~` `&`, the type prefixes `*` `?` `[]` `[N]` — for `[N]T` both `N` and `T` —, `distinct`, `#run`, `#insert`). A binary operator does not add a level (`1 + 1 + … + 1` has the depth of its operands). A file in which no token has a depth above 256 is within the limit; an implementation may accept deeper nesting. *Note:* an implementation that counts differently (e.g. one level per recursive call of its parser) must still accept every file whose depth by this definition is at most 256.
- [limit.ct.step_count] The **steps** of a compile-time evaluation are counted in an implementation-defined way, subject to: every call and every iteration of a loop the evaluation performs counts at least one step, and an evaluation counts no more steps than the operations of its compiled form it executes (e.g. IR instructions, `ir.md`). So every non-terminating evaluation exceeds the limit, and the default accepts every evaluation that executes at most 10⁹ such operations.
- *Note:* an invocation with boxed locals is a nested call, so no program can have more of them in progress than `limit.rt.calls` allows; their minimum is therefore the same as that of calls.
- [limit.ct.heap_what] `limit.ct.heap` counts memory an evaluation obtains from the compiler's allocator (that of the compile-time `System`, [later]). Memory that program code manages itself — an allocator over a local or static buffer — consists of ordinary values and is bounded only by the step limit. Without the compile-time `System`, compile-time code has no allocator from the compiler (`ct.system.where` is [later]), so E0903 cannot occur.
- [limit.ct.deterministic] Whether a compile-time evaluation exceeds `limit.ct.steps` must be a deterministic function of the program and the flags. *Note:* step counts depend on the implementation's compiled form, and this specification deliberately does not fix them: defining steps by the instructions of one IR (w1's, `ir.md`) would tie every implementation to that IR. So a program near the limit may be accepted by one implementation and rejected by another, and a constant-argument clause near `limit.ct.clause` may be decided at compile time by one and left to run time by another (a violated clause is then E0608 for one and a `requires` trap for the other). Conformance tests use evaluations that do not terminate or that stay far below the limits.

## 1. Overview

A W program is a set of **modules** (§11). A module is a directory of `.w` source files. Each file is a sequence of top-level **constant declarations** and **test blocks**. There are no module-level variables, no methods, no overloading, no implicit conversions (except those listed in §7.1.4), no exceptions, no null pointers, no garbage collector and no ambient authority: everything that allocates, performs I/O or observes the outside world receives a capability as an explicit parameter. (The runtime-owned panic path, §17.2, and instrumentation buffers, §23, are the only exceptions, and neither is observable by the program.)

## 2. Lexical structure

### 2.1 Source text

- [lex.src.utf8] A source file is a sequence of bytes that must be valid UTF-8 (E0101).
- [lex.src.bom] A byte-order mark at the start of a file is an error (E0102).
- [lex.src.nul] A NUL byte anywhere in a file is an error (E0103).
- [lex.src.lf] Lines end with LF (U+000A). [lex.src.cr] CR (U+000D) is permitted only immediately before LF and is then ignored; any other CR is an error (E0104).
- [lex.src.charset] Outside comments, string literals and character literals, only these characters may appear: printable ASCII (U+0020–U+007E), HT (tab) and LF; any other character there is an error (E0105). Non-ASCII text may appear only inside comments and literals.
- [lex.src.stray] The printable ASCII character `\` cannot begin any token; outside comments and literals it is an error (E0105).
- [lex.src.position] Positions (for diagnostics and traps) are `file:line:column`, lines and columns counted from 1, columns counted in bytes; a tab counts as one byte.

### 2.2 Whitespace and comments

- [lex.ws.separate] Space, tab and LF separate tokens. LF is significant for semicolon insertion (§2.11).
- [lex.comment.line] A comment starts with `//` and extends to the end of the line. There are no block comments. [lex.comment.lf] A comment does not hide the line's LF from semicolon insertion.
- [lex.comment.doc] The **doc comment** of a module-scope constant declaration, a field, an enum member or a union variant is the text of the maximal run of lines directly above the item's first token — above its `#tag` items (§6.6), if it has any — that each consist of optional spaces and tabs followed by a comment, with no other line between them and the item. Each line contributes the comment's text after `//`, with one leading space removed if present; the lines are joined with LF. An item without such lines has no doc comment. A doc comment has no meaning in the language: programs cannot observe it except through `ast.doc` (§24.3) and `std/lint`; tools such as the library reference generator read it.

### 2.3 Tokens

- [lex.token.longest] The lexer produces, by longest match: identifiers, keywords, directives, operators and punctuation, literals, and `;` (explicit or automatic).
- [lex.token.dollar] The token after a `$` must be an identifier with no intervening whitespace, unless the `$` is immediately followed by `(` (`lex.token.unquote`); anything else (including a keyword) is an error (E0108 at the `$`).
- [lex.token.unquote] `$` immediately followed by `(` is the single token `$(`, which begins an *unquote* (§24.2).
- [lex.token.at] `@` is a token that begins a macro invocation (§24.4). The token after it must be an identifier with no intervening whitespace; anything else (including a keyword) is an error (E0109 at the `@`).

### 2.4 Identifiers

```
IDENT = LETTER { LETTER | DIGIT } .
LETTER = "A"…"Z" | "a"…"z" | "_" .
DIGIT  = "0"…"9" .
```

- [lex.ident.case] Identifiers are case-sensitive. [lex.ident.keyword] An identifier that spells a keyword is that keyword.
- [lex.ident.blank] `_` alone is the **blank identifier**: it may be declared (the value is discarded) but never read (E0324), except as the placeholder expression in a `return` (§9.4) and as an array length `[_]` in a composite literal type (§7.7).

### 2.5 Keywords

```
assert    audit     break     case      continue  defer     distinct
else      ensures   enum      error     false     fn        for
if        import    in        none      parallel  pub       reduce
requires  return    struct    switch    test      true      union
unsafe    while     worker
```

[lex.keyword.list] These 31 words are reserved. Names such as `int`, `string`, `type`, `any`, `len`, `ok` are not keywords; they are predeclared identifiers in the universe scope (§6.1, Appendix A).

### 2.6 Directives

- [lex.directive.form] A directive is `#` immediately followed by an identifier; `#` followed by anything else is an error (E0107).
- [lex.directive.known] The known directives are `#run`, `#foreign`, `#unchecked` [later], `#insert`, `#system` [later], `#export` [later], `#quote`, `#tag`, `#lint` (§24, §6.6). Any other directive is an error (E0106 at the `#`), including `#zone` and `#count`, which were removed from the language (instrumentation is `std/prof`, §23.9).

### 2.7 Operators and punctuation

```
(    )    [    ]    {    }    ,    ;    :    ::   :=   =    $
.    ..   .*   .{   ->   ?
+    -    *    /    %    +%   -%   *%
&    |    ^    ~    !    <<   >>   &&   ||
==   !=   <    <=   >    >=
+=   -=   *=   /=   %=   +%=  -%=  *%=  &=   |=   ^=   <<=  >>=
```

- [lex.punct.dot] `.*` (dereference) and `.{` (composite literal open) are single tokens: the lexer emits `.*` when `.` is immediately followed by `*`, and `.{` when `.` is immediately followed by `{`. `..` is emitted when `.` is immediately followed by `.`.

### 2.8 Integer literals

```
INT     = DECIMAL | "0x" HEXDIGITS | "0o" OCTDIGITS | "0b" BINDIGITS .
DECIMAL = "0" | ( "1"…"9" ) { [ "_" ] DIGIT } .
HEXDIGITS = HEX { [ "_" ] HEX } .   (HEX = DIGIT | "a"…"f" | "A"…"F"; similarly OCT, BIN)
```

The primary location of every number-literal error (E0110–E0114) is the first byte of the literal.

- [lex.int.underscore] Underscores may only separate digits: a leading, trailing or doubled `_`, or one directly after the prefix, is an error (E0110).
- [lex.int.leading_zero] A decimal literal with a leading `0` followed by more digits is an error (E0111).
- [lex.int.digits] A prefix `0x`, `0o`, `0b` must be followed by at least one digit of its base; a digit not valid for the base (`0b2`, `0o8`) is an error (E0112).
- [lex.int.suffix] A literal immediately followed by a letter, digit or `_` that is not part of it (`123abc`, `0x1g`) is an error (E0112).
- [lex.int.max] The value is a non-negative integer that must not exceed 2⁶⁴ − 1 (E0113). [lex.int.fit] It must fit the type the literal takes (§7.1), checked at compile time.
- [lex.num.order] A number literal with several problems reports one, found by a single left-to-right scan that stops at the first failure (all at the literal's first byte, so this decides which code):
  1. after a prefix `0x`/`0o`/`0b`: a `_` is E0110; anything else that is not a digit of the base is E0112;
  2. in a run of digits: a `_` not followed by a digit of the base (trailing or doubled) is E0110;
  3. (decimal) a `.` followed by a decimal digit starts the fraction digits; an `e`/`E` starts an exponent, which after an optional sign must have a decimal digit (E0114; so `1e_5` is E0114, not E0110);
  4. the byte after the literal must not be a letter, digit or `_` (E0112; this covers a digit not valid for the base, `0b12`, and suffixes, `0123abc`, `00x`);
  5. only then, for a decimal integer literal (no fraction or exponent): a leading `0` followed by more digits is E0111 (so `0_1` is E0111, and `012.5`, `012e3` are valid floats);
  6. finally the value must not exceed 2⁶⁴ − 1 (E0113).

### 2.9 Float literals

```
FLOAT    = DECIMALS "." DECIMALS [ EXPONENT ] | DECIMALS EXPONENT .
DECIMALS = DIGIT { [ "_" ] DIGIT } .
EXPONENT = ( "e" | "E" ) [ "+" | "-" ] DECIMALS .
```

- [lex.float.dot] A `.` is part of a number only if immediately followed by a digit, so `0..n` lexes as `0` `..` `n`, and `1.` is `1` followed by `.`. Hex floats do not exist.
- [lex.float.exponent] An `e`/`E` (after an optional sign) must be followed by a digit (E0114).
- [lex.float.round] The value is the exact decimal value correctly rounded (to nearest, ties to even) to the target type, the float type the literal takes (§7.1): rounded once, directly — an `f32` literal is not first rounded to `f64` (`expr.untyped.float_value`).
- [lex.float.underscore] `lex.int.underscore` and `lex.int.suffix` apply to float literals (E0110, E0112).

### 2.10 Character and string literals

```
CHAR      = "'" ( CHARBYTE | ESCAPE ) "'" .
STRING    = '"' { STRBYTE | ESCAPE } '"' .
RAWSTRING = "`" { any byte except "`" } "`" .
ESCAPE    = "\n" | "\r" | "\t" | "\0" | "\\" | "\'" | '\"'
          | "\x" HEX HEX            (value must be ≤ 0x7F)
          | "\u{" HEX { HEX } "}"   (1–6 digits; a Unicode scalar value)
```

- [lex.char.one] A character literal denotes exactly one Unicode scalar value (one UTF-8 sequence or one escape); an empty literal or one with more than one character is an error (E0122 at the opening quote). Its value is that code point.
- [lex.char.unterminated] A character literal not closed on the same line is an error (E0123 at the opening quote).
- [lex.string.unterminated] A string literal must be closed on the same line: a raw LF, or the end of the file, before the closing `"` is an error (E0120 at the opening quote).
- [lex.string.value] A string literal's value is the UTF-8 encoding of its characters and escapes; it is always valid UTF-8 (`\x` is restricted to ASCII for this reason).
- [lex.raw.verbatim] A raw string (backticks) may span lines, has no escapes, and contains its bytes verbatim, except that CR-LF pairs become LF. RAWSTRING is a STRING token for the grammar. [lex.raw.unterminated] A raw string not closed before the end of the file is an error (E0121 at the opening backtick).
- [lex.escape.unknown] An escape not listed above is an error (E0124 at the backslash).
- [lex.escape.x] `\x` must be followed by exactly two hex digits with value ≤ 0x7F (E0125 at the backslash).
- [lex.escape.u] `\u` must be followed by `{`, 1 to 6 hex digits and `}`, denoting a Unicode scalar value (E0126 at the backslash).
- [lex.literal.charset] `lex.src.utf8`, `lex.src.nul` and `lex.src.cr` apply inside literals and comments too.
- [lex.literal.order] A character or string literal has at most one error, found in this order:
  1. **Extent.** The literal ends at the first `'` (character) or `"` (string) on the same line that is not escaped, where a `\` escapes the byte after it unless that byte is a line feed (or the CR of a CR-LF) or the end of the file: a line break cannot be escaped. If there is no such quote the literal is unterminated (E0123 / E0120 at the opening quote), whatever it contains: `"\q` + LF, `"abc\` + LF, `'a\` + LF and `'ab` + LF are all unterminated.
  2. **Contents**, left to right: the first malformed escape (E0124–E0126) or invalid byte (`lex.literal.charset`) between the quotes.
  3. **Count** (character literals): the contents must denote exactly one character (E0122: `''`, `'ab'`). So `'a\q'` is E0124 (step 2), not E0122.

### 2.11 Automatic semicolons

- [lex.semi.insert] The lexer inserts a `;` token, marked *automatic*, at a line feed or at end of file, if the last token on that line is one of:
  - an identifier;
  - an INT, FLOAT, CHAR or STRING literal (for a raw string spanning lines, "the line" is the line containing its closing backtick);
  - one of the keywords `break` `continue` `return` `true` `false` `none`;
  - the directive `#system` (an operand, §13.4);
  - one of `)` `]` `}` `.*`.
- [lex.semi.only] Nothing else inserts semicolons. Consequences (as in Go):
  - A line that ends in an operator, `,`, `(`, `[`, `{`, `.{` or `:` continues on the next line. Multi-line lists therefore need a trailing comma, which every list in the grammar permits.
  - `else` must be on the same line as the `}` that precedes it.
- [lex.semi.position] The position of an automatic `;` is the column just after the last byte of the token that caused it, on that token's (last) line.
- The only place where the parser treats an automatic `;` specially is after a function signature (`syn.fn.skip_semi`, §3.4).

## 3. Grammar

[syn.grammar.full] The productions of this section define the syntax. A token sequence that does not match them is an error (E0201, located by `diag.loc.syntax`), except where a more specific code is given. An implementation parses all of it, including [later] productions (`conf.parse.full`).

### 3.1 Files and top level

```
File        = { [ TopDecl ] ";" } .
TopDecl     = [ "pub" ] Name ConstRest
            | TestDecl
            | InsertDecl
            | MacroCall                              (§24.4)
            | TagItem                                (§6.6)
            | LintDecl .                             (§24.8)
ConstRest   = "::" Expr
            | ":" TypeExpr ":" Expr .
TestDecl    = "test" Str [ "(" [ Param ] ")" ] Block .
InsertDecl  = "#insert" Expr .                       (§24.4)
TagItem     = "#tag" Expr .                          (§6.6)
LintDecl    = "#lint" Expr .                         (§24.8)

Name        = IDENT | Unquote .                      (Unquote: §24.2)
Str         = STRING | Unquote .                     (Unquote: §24.2)
```

- [syn.name.unquote] `Name` and `Str` stand for an IDENT and a STRING; their `Unquote` alternative is valid only inside a `Quote` (`syn.unquote.where`), where it is replaced by an identifier or a string when the quote is evaluated (`code.quote.convert`). Outside quotes, `Name` is IDENT and `Str` is STRING.

- [syn.top.no_vars] There are no module-level variables: `x : T = e` or `x : T` at top level is an error (E0221 at the name).

### 3.2 Statements

```
Block        = "{" StmtList "}" .
StmtList     = [ Stmt ] { ";" [ Stmt ] } .

Stmt         = Block
             | IfStmt | WhileStmt | ForStmt | ParallelStmt | SwitchStmt
             | ReturnStmt | BreakStmt | ContinueStmt | DeferStmt
             | UnsafeStmt | UncheckedStmt | AssertStmt
             | SimpleStmt .

SimpleStmt   = ExprList [ SimpleTail | Block ] [ OrElse ] .   (Block: a trailing block argument, §24.4)
OrElse       = "else" ( [ Name [ "," Name ] ] Block | "return" [ "." Name ] ) .   (§8.12)
SimpleTail   = ":=" ExprList
             | "=" ExprList
             | AssignOp Expr
             | "::" Expr
             | ":" ( LoopStmt | TypeExpr [ ( "=" | ":" ) Expr ] ) .
LoopStmt     = WhileStmt | ForStmt | ParallelStmt .
AssignOp     = "+=" | "-=" | "*=" | "/=" | "%=" | "+%=" | "-%=" | "*%="
             | "&=" | "|=" | "^=" | "<<=" | ">>=" .

IfStmt       = "if" Cond Block [ "else" ( IfStmt | Block ) ] .
WhileStmt    = "while" Cond Block .
Cond         = Expr [ ":=" Expr ] .
ForStmt      = "for" ForHead Block .
ForHead      = [ "&" ] Name [ "," Name ] "in" Expr [ ".." Expr ] .
ParallelStmt = "parallel" "(" Expr ")"
               ( "for" ForHead { Reduction } [ WorkerClause ] Block
               | [ WorkerClause ] Block ) .
WorkerClause = "worker" "(" IDENT "," Expr ")" .
Reduction    = "reduce" "(" ReduceOp ")" IDENT .
ReduceOp     = "+" | "*" | "&" | "|" | "^" | IDENT .
SwitchStmt   = "switch" Expr "{" { Unquote [ ";" ] } { CaseItem } "}" .   (Unquote: §24.2)
CaseItem     = { TagItem [ ";" ] } CaseClause .                          (TagItem: §6.6)
CaseClause   = ( "case" ExprList | "else" ) ":" StmtList .
ReturnStmt   = "return" [ ExprList ] .
BreakStmt    = "break" [ Name ] .
ContinueStmt = "continue" [ Name ] .
DeferStmt    = "defer" ( Block | SimpleStmt ) .
UnsafeStmt   = "unsafe" Block .
UncheckedStmt = "#unchecked" Block .                 [later] (§14.10)
AssertStmt   = ( "assert" | "audit" ) "(" Expr [ "," Str { "," Expr } ] [ "," ] ")" .
```

- [syn.case.end] A `StmtList` inside a `CaseClause` ends at the next `case`, `else`, `#tag` or `}`.

**Shapes of `SimpleStmt`.** [syn.simple.shape] The parser accepts the cover grammar above; the following restrictions are checked immediately after parsing (still without a symbol table). They are syntax errors (`diag.report.syntax_first` applies).

| Form | Restriction | Code |
|---|---|---|
| `ExprList` alone | exactly one expression, which must be a call (§8.3), an `#insert`, a macro invocation (§24.4) or an `Unquote` (§24.2) | E0210 at the first expression |
| `ExprList Block` | exactly one expression, which must be a macro invocation (a `MacroCall` without a suffix): an invocation with a trailing block argument (§24.4) | E0201 at the `{` (as if the production did not exist) |
| `a, b := e1, e2` / `a, b := f()` | every left expression is an IDENT (or `_`) | E0211 at the first offending left expression |
| `a = e`, `a, b = e1, e2` | left expressions are places (checked later, §7.11) | — |
| `a op= e` | exactly one left expression | E0212 at the second left expression |
| `x :: e` | exactly one left element, an IDENT; local constant | E0212 / E0213 |
| `x : T`, `x : T = e`, `x : T : e` | exactly one left element, an IDENT; variable / typed constant | E0212 / E0213 |
| `name : while…` / `for…` / `parallel…` | exactly one left element, an IDENT: a loop label | E0212 / E0213 |
| `… OrElse` | [syn.else.shape] only after `ExprList ":=" Expr` or `ExprList "=" Expr` (one right expression), or after an `ExprList` alone that is a single call (§8.12) | E0201 (`diag.loc.syntax`: the `else` itself after `:=`/`=` with several right expressions); E0210 at the expression after an `ExprList` alone that is not a call |

E0212 is located at the second left element; E0213 (left element not an IDENT) at the left element. An `Unquote` without `..` is accepted wherever these shapes, `syn.cond.ident`, `syn.expr.elem_named` and `syn.results.named` require an IDENT (so `$(n) :: e` and `$(l): while …` are a constant and a label).

- [syn.exprlist.trailing] A trailing comma does not add an element: the `ExprList` `f(),` has one expression, so the statement `f(),` (before an explicit `;` or a `}`; at the end of a line the `,` continues the statement, `lex.semi.only`) is the single call `f()`, and `a, = f()` assigns to one place.

- [syn.cond.ident] **`Cond`.** `if e {` tests a `bool`. `if x := e {` unwraps an optional (§8.4); the left side must be an IDENT (E0214 at it). Same for `while`.
- [syn.reduce.op] **`ReduceOp`.** The IDENT alternative must be `min` or `max` (E0216 at it).
- [syn.parallel.select] **`ParallelStmt`.** After the pool expression's `)`, the token `for` selects a parallel loop; `worker` or `{` selects a task block (§15.4). [syn.parallel.label] A label (`name: parallel …`) is valid only on a parallel loop (E0215 at the label).
- [syn.unquote.where] **Unquotes** (§24.2). An `Unquote` may appear only inside a `Quote` (E0222 at the `$(`); its operand is not inside the `Quote` (it may contain a `Quote` but no `Unquote`).
- [syn.unquote.list] An `Unquote` with `..` (a *list splice*) may appear only as an item of an `ArgList`, `ElemList`, `ExprList`, `ParamList`, `ResultList`, `FieldList`, `MemberList`, `VariantList`, `StmtList` or `QuoteList`, or before the first `CaseClause` of a `SwitchStmt` (E0225 at the `..`). An `Unquote` without `..` may appear as an `Operand` and as the `Name` or `Str` of the productions that use them. In a `Param`, `Field`, `Member` or `Variant`, an item that begins with `$(` is a list splice if `..` follows the `$(`, and otherwise a `Name` (Appendix B). An `Unquote` before the cases of a `SwitchStmt` must have `..` (E0201 at the token after the `$(`).
- [syn.quote.nest] A `Quote` inside a `Quote` is an error (E0223 at the inner `#quote`).
- [syn.tag.target] **Tags** (§6.6). A `TagItem` must be followed in its list (after any further `TagItem`s) by an item it can apply to: in a `File` or `QuoteList`, a constant declaration (`[ "pub" ] Name ConstRest`, or in a `QuoteList` a `SimpleStmt` of the form `x :: e` or `x : T : e`); in a `FieldList`, `MemberList` or `VariantList`, a field, member or variant; in a `SwitchStmt` (a `CaseItem`) or a `QuoteList`, also a `CaseClause` (E0224 at the `#tag`).

### 3.3 Expressions

```
ExprList    = Expr { "," Expr } [ "," ] .
Expr        = AndExpr { "||" AndExpr } .
AndExpr     = CmpExpr { "&&" CmpExpr } .
CmpExpr     = AddExpr [ CmpOp AddExpr ] .
CmpOp       = "==" | "!=" | "<" | "<=" | ">" | ">=" .
AddExpr     = MulExpr { AddOp MulExpr } .
AddOp       = "+" | "-" | "+%" | "-%" | "|" | "^" .
MulExpr     = Unary { MulOp Unary } .
MulOp       = "*" | "/" | "%" | "*%" | "<<" | ">>" | "&" .

Unary       = PrefixOp Unary
            | TypePrefix { Suffix }
            | Operand { Suffix } .
PrefixOp    = "-" | "!" | "~" | "&" .
TypePrefix  = TypeOp ( TypePrefix | Operand { PlainSuffix } ) .
TypeOp      = "*" | "?" | "[" [ Expr ] "]" .

Suffix      = PlainSuffix | Literal .
PlainSuffix = "(" [ ArgList ] ")"
            | "[" IndexBody "]"
            | "." Name
            | ".*" .
IndexBody   = ".." [ Expr ] | Expr [ ".." [ Expr ] ] .
ArgList     = Arg { "," Arg } [ "," ] .
Arg         = [ ".." ] Expr .
Literal     = ".{" [ ElemList ] "}" .
ElemList    = Elem { "," Elem } [ "," ] .
Elem        = Expr [ "=" Expr ] .

Operand     = IDENT | INT | FLOAT | CHAR | STRING
            | "true" | "false" | "none"
            | "(" Expr ")"
            | "." Name
            | Literal
            | "$" IDENT
            | FnExpr
            | "unsafe" FnExpr
            | StructType | EnumType | UnionType
            | "distinct" Unary
            | "import" STRING
            | "error" STRING
            | "#run" Unary
            | "#system"                              [later] (§13.4)
            | "#foreign" STRING Unary                (Unary in type context; §14.12)
            | "#export" STRING FnExpr                [later] (§14.12)
            | MacroCall                              (§24.4)
            | "#insert" Unary                        (§24.4)
            | Quote                                  (§24.2)
            | Unquote .                              (§24.2; only inside a Quote)

MacroCall   = "@" IDENT { "." IDENT } "(" [ ArgList ] ")" .
Quote       = "#quote" ( "(" Expr ")" | "{" QuoteList "}" ) .
QuoteList   = [ QuoteItem ] { ";" [ QuoteItem ] } .
QuoteItem   = Stmt | "pub" Name ConstRest | TestDecl | TagItem | CaseClause .
Unquote     = "$(" [ ".." ] Expr ")" .
```

- [syn.expr.type_prefix] **Type prefixes vs. literals.** In `[3]int.{1, 2, 3}` the type prefix `[3]` applies to `int` only, and the literal `.{…}` then applies to the whole type `[3]int`: the operand of a `TypePrefix` takes only `PlainSuffix`es, never a `Literal`. A `Literal` after a type prefix applies to the complete prefixed type. In `&Node.{…}` (a value prefix) the operand is the whole postfix expression `Node.{…}`.
- [syn.expr.elem_named] `Elem` is `field = value` when it has the form `Expr "=" Expr`; the first `Expr` must then be a single IDENT (E0217 at it).
- [syn.expr.cmp_chain] Comparisons do not chain: in `a < b < c` the second operator is an unexpected token (E0201 at it).
- `"$" IDENT` is valid only inside a parameter type (§12.1, `generic.dollar.where`).
- `Arg` with `..` (a *spread*) is valid only as the last argument of a call to a variadic function (§9.7). `..` cannot start an `Expr`, so the choice is LL(1).
- [syn.foreign.type_ctx] In `#foreign STRING Unary` the `Unary` is parsed with the type-context flag set, so `#foreign "puts" unsafe fn(s: rawptr) -> i32` is a function type, never a literal.
- `TypeExpr` (used in §3.1, §3.2, §3.4) is `Expr` parsed in **type context** (§3.4).

### 3.4 Functions and type literals

```
FnExpr      = "fn" "(" [ ParamList ] ")" [ "->" Results ] FnTail .
FnTail      = { Contract } [ Block ]          (expression context only; empty in type context)
ParamList   = Param { "," Param } [ "," ] .
Param       = [ "$" ] Name ":" [ ".." ] TypeExpr | Unquote .
Results     = "(" ResultList ")" | TypeExpr .
ResultList  = Result { "," Result } [ "," ] .
Result      = TypeExpr [ ":" TypeExpr ] .
Contract    = ( "requires" | "ensures" ) [ "audit" ] Expr .

StructType  = "struct" "{" FieldList "}" .
FieldList   = [ FieldItem ] { ";" [ FieldItem ] } .
FieldItem   = Field | TagItem .                       (TagItem: §6.6)
Field       = [ "pub" ] Name ":" TypeExpr | Unquote .
EnumType    = "enum" [ TypeExpr ] "{" MemberList "}" .
MemberList  = [ MemberItem ] { ";" [ MemberItem ] } .
MemberItem  = Member | TagItem .
Member      = Name [ "=" Expr ] | Unquote .
UnionType   = "union" "{" VariantList "}" .
VariantList = [ VariantItem ] { ";" [ VariantItem ] } .
VariantItem = Variant | TagItem .
Variant     = Name [ ":" TypeExpr ] | Unquote .
```

- [syn.type_ctx.flag] **Type context.** `TypeExpr` is an `Expr` parsed with a *type-context flag*. The flag has exactly one effect: an `FnExpr` parsed while it is set is a function **type** — it never takes contracts or a body.
- [syn.type_ctx.where] The flag is set for parameter types, result types, field and variant types, enum backing types, and the declared type in `x : T …` / `X : T : …`. [syn.type_ctx.reset] It is inherited by nested sub-expressions except inside parentheses `( … )`, call arguments, index expressions, array lengths `[ … ]T`, enum member values (`a = e` in an `EnumType`) and literal elements, which reset it: every value position nested in a type expression is parsed as an ordinary expression. Thus in `make :: fn() -> fn(x: int) -> int { … }` the `{` belongs to `make`.
- [syn.fn.skip_semi] **Function literal vs. function type (expression context).** After the signature, the parser applies this rule before each `Contract` and before the `Block`: *if the current token is an automatic `;` and the token after it is `requires`, `ensures` or `{`, skip the `;`*. Then: if the current token is `requires`/`ensures`, parse a contract and repeat; if it is `{`, parse the body.
- [syn.fn.literal_or_type] A signature followed by a body is a function literal; one followed by neither contracts nor body is a function type. Consequently a function type in expression context that is followed by a `{` (on the same or the next line) is taken to be a literal; parenthesize it, `(fn() -> int)`, if a block statement really follows.
- [syn.fn.contract_body] Contracts without a body are an error (E0220 at the first token of the signature: `fn`, or `unsafe` for `unsafe fn`).
- [syn.results.paren] **Results.** If `->` is followed by `(`, what follows is always a `ResultList` (so `-> (int)` is a one-element list, which means the same as `-> int`).
- *Note:* `Error(D)` as the type of the last result is a `TypeExpr` of call form; its meaning is given in §10.5 (`err.detail.form`).
- [syn.results.named] A `Result` is named if it has the form `TypeExpr ":" TypeExpr`; its first `TypeExpr` must then be a single IDENT (E0219 at it). [syn.results.all_or_none] Either all results are named or none are (E0218 at the first result whose namedness differs from the first result's).
- [syn.enum.backing] **Enum backing type.** If `enum` is followed by `{` there is no backing type.

## 4. Operators and precedence

[syn.prec.table] Binary operators have these precedence levels and associativity:

| Level | Operators | Associativity |
|---|---|---|
| 7 (highest) | postfix: call `f(x)`, index `a[i]`, slice `a[i..j]`, select `a.b`, deref `a.*`, literal `T.{…}` | left |
| 6 | prefix: `-` `!` `~` `&`; type prefixes `*T` `?T` `[]T` `[N]T`; `distinct`; `#run` | right |
| 5 | `*` `/` `%` `*%` `<<` `>>` `&` | left |
| 4 | `+` `-` `+%` `-%` `\|` `^` | left |
| 3 | `==` `!=` `<` `<=` `>` `>=` | none: `a < b < c` is a syntax error |
| 2 | `&&` | left |
| 1 (lowest) | `\|\|` | left |

[syn.prec.no_ops] `..` is not an operator; it appears only in `ForHead` and `IndexBody`. Assignment is a statement, not an operator. There is no `++`/`--`, no ternary, no comma operator.

## 5. Types

### 5.1 Summary

[type.layout.table] Sizes, alignments, zeroability, zero values and optional niches:

| Type | Size | Align | Zeroable | Zero value | Optional niche |
|---|---|---|---|---|---|
| `bool` | 1 | 1 | yes | `false` | — |
| `i8` `u8` | 1 | 1 | yes | `0` | — |
| `i16` `u16` | 2 | 2 | yes | `0` | — |
| `i32` `u32` | 4 | 4 | yes | `0` | — |
| `i64` `u64` (`int` `uint`) | 8 | 8 | yes | `0` | — |
| `f32` / `f64` | 4 / 8 | 4 / 8 | yes | `0.0` | — |
| `rune` | 4 | 4 | yes | U+0000 | — |
| `Error` | 4 | 4 | yes | `ok` | — |
| `string` | 24 | 8 | yes | `""` | `len` = all ones |
| `bytes` | 24 | 8 | yes | empty | `len` = all ones |
| `[]T` | 24 | 8 | yes | empty | `len` = all ones |
| `*T` | 16 | 8 | **no** | — | `addr` = 0 |
| `any` | 24 | 8 | **no** | — | `addr` = 0 |
| `fn(…) -> …` | 8 | 8 | **no** | — | address 0 |
| `rawptr` | 8 | 8 | yes | address 0 | — |
| `?T` | see §5.10 | | yes | `none` | — |
| `[N]T` | `N*size(T)` | `align(T)` | iff `T` zeroable or `N = 0` | all elements zero | — |
| `struct` | §5.11 | | iff every field zeroable | every field zero | — |
| `enum` | backing type | | iff some member has value 0 | that member | — |
| `union` | §5.13 | | iff first variant has no payload or a zeroable payload | first variant, zero payload | — |
| `distinct T` | as `T` | as `T` | as `T` | as `T` | as `T` |
| `type` | comptime only | | | | |
| `code` | comptime only (§24.1) | | yes | absent code | — |
| `StaticId` | 4 | 4 | yes | no key (§13.11) | — |

- [type.alias.int] `int` is an alias of `i64` and `uint` an alias of `u64` (the same types, not distinct ones).
- [type.layout.multiple] Every size is a multiple of its alignment.
- [type.size.max] A type whose size would be 2⁶² bytes or more is an error (E0420 at the type expression or declaration name).

### 5.2 Integers

- [type.int.twos] Signed integers are two's complement.
- [type.int.trap] Arithmetic `+ - *`, unary `-`, `/`, `%` and `cast` **trap** (`overflow`, `division`, `cast`) when the mathematical result is not representable (§17). There is no undefined or wrapping behaviour on the ordinary operators.
- [type.int.wrap] `+%` `-%` `*%` (and their `op=` forms) wrap modulo 2ⁿ.
- [type.int.div] `/` truncates toward zero; `%` has the sign of the dividend; `a == (a/b)*b + a%b`. [type.int.div_zero] Division or remainder by zero traps (`division`). [type.int.div_min] `MIN / -1` and `MIN % -1` trap (`division`).
- [type.int.bitwise] `&` `|` `^` are bitwise; unary `~` is bitwise complement (integers only).
- [type.int.shift] `a << n`, `a >> n`: `n` may have any integer type; traps (`shift`) if `n < 0` or `n ≥` bit width of `a`. `<<` discards bits shifted out (it never traps on value). `>>` is arithmetic for signed and logical for unsigned types. The result has the type of `a`.
- [type.int.same] Both operands of every other binary operator must have the same type (after literal typing, §7.1) (E0445).
- [type.int.checked] Builtins `add_checked(a, b)`, `sub_checked(a, b)`, `mul_checked(a, b)` return `(T, bool)`: the wrapped result and `true` if no overflow occurred.

### 5.3 Floats

- [type.float.ieee] `f32` and `f64` are IEEE 754 binary32/binary64 with round-to-nearest-even.
- [type.float.notrap] Float operations never trap: division by zero yields ±inf or NaN.
- [type.float.no_rem] `%` is not defined on floats (E0446).
- [type.float.cmp] Comparisons follow IEEE (NaN compares unequal to everything, including itself). [type.float.neg] Unary `-` negates the sign bit.

### 5.4 `bool`

- [type.bool.values] Values `true` and `false`, stored as 1 and 0.
- [type.bool.ops] `!`, `&&`, `||` (short-circuit) operate only on `bool` (E0446). There is no conversion from integers to `bool`.

### 5.5 `rune`

- [type.rune.scalar] `rune` is a distinct 32-bit type whose values are always Unicode scalar values (0–0x10FFFF excluding 0xD800–0xDFFF). `cast(rune, x)` traps (`cast`) if `x` is not a scalar value.
- [type.rune.ops] Runes support `==`, `!=`, `<`, `<=`, `>`, `>=` only (no arithmetic, E0446; cast to `u32` for that).

### 5.6 `string`

- [type.string.utf8] A `string` is an immutable view of a sequence of bytes that is **always valid UTF-8**. Representation: a slice header `{addr, gen, hoff, len}` (§14.2), identical to `[]u8`, but a distinct type with no conversion to or from `[]u8` in safe code.
- [type.string.construct] Validity is established at construction: literals are validated by the compiler; `str.from_bytes` validates and copies; `str.view_bytes` (no copy) is an `unsafe` function. The bytes behind a string are never written through any safe-code reference.
- [type.string.len] `len(s)` is the byte length (`int`). [type.string.index] `s[i]` is the byte at `i` (`u8`, bounds-checked, not assignable).
- [type.string.slice] `s[a..b]` is a substring; it traps (`bounds`) unless `0 ≤ a ≤ b ≤ len(s)`, and then traps (`string boundary`) unless both `a` and `b` are code point boundaries (index `len(s)`, or a byte that is not `0b10xxxxxx`); `a` is checked before `b`.
- [type.string.iter] `for c in s` iterates runes; `for c, i in s` also binds the byte offset `i` of each rune (§8.6).
- [type.string.eq] `==` and `!=` compare contents byte-wise. There are no other operators on strings (no `+`, no `<`; E0446); see `std/str`.
- [type.string.zero] The zero value is the empty string (all fields zero).

### 5.7 Arrays `[N]T`

- [type.array.value] An array is a fixed-length value type: assignment and parameter passing copy all elements.
- [type.array.len] `N` is a comptime-known (E0486) non-negative (E0408) value of an integer type (E0406), converted to `int`. `len(a)` is `N` (comptime-known).
- [type.array.index_ct] Indexing with a comptime-known index is checked at compile time (E0442, `ct.known.fold`); otherwise it is bounds-checked at runtime.
- [type.array.infer_len] `[_]T` is permitted only as the type of a composite literal (E0405): `[_]int.{1, 2, 3}` has type `[3]int`.

### 5.8 Slices `[]T`

- [type.slice.view] A slice is a view `{addr, gen, hoff, len}` of `len` consecutive `T`s in one allocation (§14.2). Indexing `s[i]` is bounds-checked and generation-checked. Slices have no capacity.
- [type.slice.zero] The zero value is the empty slice (all fields zero). Indexing it traps (`bounds`).
- [type.slice.no_eq] Slices are not compared with `==` (E0446).
- There are no slice literals; slice an array (`a[..]`) or allocate (`mem.make`).

### 5.9 Pointers `*T`

- [type.ptr.nonnull] A `*T` is a checked reference to one `T` (§14). It is never null; "maybe absent" is `?*T`.
- [type.ptr.no_arith] There is no pointer arithmetic and no conversion to or from integers or `rawptr` in safe code (E0446, E0467).
- [type.ptr.autoderef] Selection `p.f` and indexing `p[i]` (for `p: *[N]T`) dereference automatically, one level only (E0454 for two levels). `p.*` dereferences explicitly and is a place.
- [type.ptr.eq] `p == q` compares addresses only.

### 5.10 Optionals `?T`

- [type.opt.form] `?T` holds either a `T` or nothing (`none`). [type.opt.nested] `??T` is an error (E0403).
- [type.opt.niche] **Niche layout:** if `T` is `*U`, `any`, a function type, `[]U` or `string` (or a `distinct` of one), `?T` has the same size and layout as `T`, and `none` is represented by the niche value in the table in §5.1 (address 0 for pointers and functions; `len = 0xFFFF_FFFF_FFFF_FFFF` for slices and strings, with the other fields zero).
- [type.opt.flag] **Flag layout:** otherwise `?T` is the payload at offset 0 followed by a `bool` *present* flag at offset `size(T)`, total size rounded up to `align(T)`. `none` has the flag 0 and the payload bytes zero.
- [type.opt.zero] `?T` is always zeroable; its zero value is `none`.
- [type.opt.wrap] A `T` converts implicitly to `?T` (§7.1.4). `none` converts implicitly to any `?T`.
- [type.opt.ops] Operations: `x == none`, `x != none`; unwrap with `if v := x { … }` / `while v := x { … }` (§8.4) or `unwrap(x)` (traps `unwrap` on `none`). There is no implicit unwrap and no other operator (E0446).
- [type.opt.no_interior] There is no way to form a pointer into the payload of an optional (§14.7).

### 5.11 Structs

- [type.struct.fields] `struct { a: A; pub b: B }` — fields in declaration order. [type.struct.unique] Field names are unique (E0410 at the second). Fields are internal to the declaring module unless marked `pub` (§11.4).
- [type.struct.layout] **Layout:** each field is placed at the next offset aligned to its alignment; the size is rounded up to the largest field alignment. The empty struct has size 0, alignment 1. Fields are never reordered.
- [type.struct.no_eq] Structs are not compared with `==` (E0446).
- [type.struct.recursive] A struct type may not contain itself by value (directly or through arrays, optionals or unions; E0419); it may through `*T`, `?*T` or `[]T`.

### 5.12 Enums

- [type.enum.backing] `enum { red; green; blue }` or `enum u8 { a = 1; b; c = 10 }`. The backing type must be an integer type (E0414); default `u32`.
- [type.enum.values] Explicit member values are comptime-known (E0486) integers of the backing type; a member without a value gets the previous member's value + 1 (the first gets 0).
- [type.enum.fit] A member value not fitting the backing type (including an implicit previous + 1) is an error (E0416 at the member name).
- [type.enum.dup_value] Two members with the same value are an error (E0417 at the later member's name). [type.enum.dup_name] Member names are unique (E0411 at the second).
- [type.enum.nonempty] At least one member is required (E0413 at `enum`).
- [type.enum.select] Members are written `E.member`, or `.member` where the expected type is `E` or `?E` (§7.3).
- [type.enum.closed] An enum value is always one of its members: `cast(E, x)` traps (`cast`) if `x` is not a member's value. `cast(I, e)` converts to an integer type (traps if it does not fit).
- [type.enum.ops] Enums support `==`, `!=` and `switch`. No arithmetic, no ordering (E0446).

### 5.13 Tagged unions

- [type.union.variants] `union { num: i64; neg: *Expr; eof }` — variants with an optional payload type. [type.union.unique] Variant names are unique (E0412 at the second). [type.union.nonempty] At least one variant (E0413 at `union`).
- [type.union.layout] **Layout:** a tag of type `u8` (≤ 256 variants) or `u16` (≤ 65536) at offset 0 holding the variant's index in declaration order; the payload area at offset `align_up(size(tag), A)` where `A` is the maximum payload alignment (1 if none); the size is `align_up(payload_offset + max payload size, max(A, align(tag)))`. [type.union.max] More than 65536 variants is an error (E0418 at `union`).
- [type.union.construct] **Construction:** `U.v(payload)` or, for a payloadless variant, `U.v`; with an expected type, `.v(payload)` / `.v`. A payload variant used without its payload, or a payloadless one with parentheses, is an error (E0455 at the variant name); a constructor takes exactly one payload argument (E0460/E0461).
- [type.union.inspect] **Inspection:** `switch` (§8.7), or `u.v` for a variant `v` with payload type `P`, which yields `?P` (a copy of the payload, or `none` if `u` holds another variant). [type.union.inspect_bad] `u.v` on a payloadless variant, or on a variant whose payload type is optional, is an error (E0455).
- [type.union.no_eq] Unions are not compared with `==` (E0446). There is no way to form a pointer into a union's payload (§14.7). Untagged unions exist only in `unsafe` code [later].

### 5.14 Function types

- [type.fn.identity] `fn(a: A, b: B) -> (R1, R2)`, optionally `unsafe fn(…)`. Parameter names are required but are not part of the type. Two function types are identical iff their parameter types (including variadic-ness, §9.7), result types (including the detail type of an error function, `err.detail.identity`) and `unsafe`-ness are identical.
- [type.fn.value] A function value is a code address. Function values are not zeroable (no null functions); use `?fn(…)`. `==` compares addresses.
- [type.fn.no_dollar] Function types may not contain `$` parameters (E0422).
- [type.fn.generic_value] Generic functions are not values (E0807).
- [type.fn.no_closures] There are no closures: a function literal may not refer to the runtime locals or parameters of an enclosing function (§9.6).

### 5.15 `Error`

[type.error.repr] An `Error` is a 32-bit value: 0 is `ok` (no error); every other value identifies one error declaration (§10). It supports `==`, `!=`, `switch`.

### 5.16 `any`

- [type.any.repr] `any` is a type-erased reference to a value of some type: a checked reference (16 bytes) followed by a `u32` type id and 4 bytes of padding. It is an ordinary value type (`[]any`, `?any` and `*any` are all valid). It is not zeroable.
- [type.any.produce] It is produced by `to_any(p)` (a reference to an existing `T`), or implicitly for arguments of a `..any` variadic parameter (§9.7).
- [type.any.consume] It is consumed by `from_any(T, a)` (a `*T`, trapping `any type` on mismatch), `any_is(a, T)`, `any_id(a)`, `any_type_name(a)`, and the type switch (§8.7).
- [type.any.eq] Two `any` values compare with `==` by reference address and type id.

### 5.17 `type`

- [type.type.ct_only] The type of types. Values of type `type` exist only at compile time (§13). `type` values support `==`, `!=` and the type builtins (Appendix A).
- [type.type.no_runtime] `type` and the other compile-time-only types (§13.9: `?type`, `TypeInfo`, a struct with a `type` field, …) have values only at compile time. Outside compile-time positions (§13.1), in a function that is neither a type function nor has a compile-time-only signature (`ct.only.body`), a variable or binding of a compile-time-only type, a call whose result has one, and any other use of a value of one that is not comptime-known is an error (E0485: for a variable whose type is written, at that type expression; for a variable whose type is inferred, `t := int`, at its initialiser value; for a binding, at its name; for a call, at the call; otherwise at the expression). Comptime-known values may be used, for what can be read from them (`size_of(T)`, `field_info(S, 0).name`). [type.type.mismatch] A `type` value where a value of another type is required is not assignable (E0450, `expr.assignable`), not E0485: `return int` in a function returning `int`.

### 5.18 `distinct T`

- [type.distinct.new] `Id :: distinct u32` creates a new nominal type with the representation, operators, zero value and literal compatibility of `u32`, but not assignable to or from `u32` (or any other `distinct u32`) without `cast`, which never traps between a distinct type and its base.
- [type.distinct.not_type] `distinct type` is an error (E0421).

### 5.19 `rawptr`

[type.rawptr.ops] `rawptr` is an untyped machine address (8 bytes, zero value address 0). In safe code a `rawptr` may be stored, copied and compared with `==`; every other operation (arithmetic, load, store, conversion) requires `unsafe` (§14.9; E0702, E0703).

### 5.20 Type identity and names

- [type.expr.position] An expression in a type position (§13.1) must be a comptime-known (E0486) value of type `type` (E0401 at its first token).
- [type.identity.predeclared] Predeclared types are distinct from each other, except the aliases `int`=`i64`, `uint`=`u64`.
- [type.identity.structural] Composite types `*T`, `[]T`, `[N]T`, `?T`, function types are **structural**: identical iff their components are identical.
- [type.identity.nominal] `struct`, `enum`, `union` and `distinct` types are **nominal**: each evaluation of such a type expression creates a new type. A type expression at module scope is evaluated once. [type.identity.memo] Inside a type function (§12.3) or any generic instantiation, results are per instantiation: `List(int)` is one type everywhere.
- [type.identity.alias] `X :: T` makes `X` an alias: the same type, not a new one.
- [type.name.canonical] Each type has a **canonical name**, used by `type_name`, `any_type_name`, trap messages and for deterministic numbering:
  - predeclared types by their name, with `int`/`uint` written `i64`/`u64`;
  - `*T`, `[]T`, `[N]T` (N in decimal), `?T` by prefixing the component's canonical name;
  - function types as `fn(P1, P2) -> R` or `-> (R1, R2)` (parameter types only, `..T` for a variadic parameter, no `->` part without results), prefixed with `unsafe ` for unsafe function types; the last result of an error function (§10.5) is written `Error`, or `Error(D)` with `D`'s canonical name when its detail type `D` is not `NoDetail` (`fn(*std/core.Fs, string) -> (std/core.File, Error(std/core.FsDetail))`);
  - a nominal type that is the value of a module-scope constant: the canonical module path (`main` for the root module), `.`, the constant's name (`std/str.Builder`); of a block-scope constant: the display name of the enclosing function (§9.9), `.`, the constant's name (`main.main.Node`);
  - a nominal type created by a type-function instantiation and returned as its result (`generic.typefn.created`), even if it is also the value of a block-scope constant of the body: the type function's canonical name followed by the arguments in parentheses, separated by `, `, each in its canonical form (`type.name.ct_value`) (`std/list.List(i64)`, `main.P(i64, 3, "q")`);
  - any other nominal type (anonymous): the module path, `.<`, the keyword (`struct`, `enum`, `union`, `distinct`), a space, the display path and `line:col` of the keyword, `>` (`main.<struct a.w:12:8>`).
- [type.name.ct_value] The **canonical form of a compile-time argument** (used by `type.name.canonical` and `fn.name.display`) is, by the argument's type (a `distinct` type as its base type, except that `Type` below is the distinct type's name):
  - a type: its canonical name; an integer: decimal, with `-` for negative values; `bool`: `true`/`false`; a float: `trap.format.float` for its width (`1.5`, `-0.0`, `1.0e+300`);
  - a `rune` as a character literal and a `string` as a string literal: the delimiting quote (`'` or `"`), the bytes of its UTF-8 encoding, the quote; where `\` and that quote are written `\\` and `\'` or `\"`, LF `\n`, CR `\r`, tab `\t`, every other byte below 0x20 and 0x7F as `\x` and two lowercase hex digits (`\x00`), and every other byte verbatim (`'x'`, `'\''`, `'"'`, `'é'`, `"a\"b\n"`);
  - an enum value: `Type.member`; an `Error`: `error_name(e)` (`main.Oops`, `ok`); a function: its display name (`fn.name.display`);
  - an optional: `none`, or the payload's form;
  - a union value: `Type.variant`, followed by the payload's form in parentheses if the variant has a payload (`main.U.i(4)`, `main.U.n`);
  - an array: `Type.{` the elements' forms separated by `, ` `}` (`[2]i64.{1, 2}`); a struct: `Type.{` `name = ` and the form of each field, in declaration order, separated by `, ` `}` (`main.S.{a = 1, b = true}`);
  where `Type` is the canonical name of the value's type. A zero value (`T.{}`) has the same form as the equal value written out (`main.S.{a = 0, b = false}`).

### 5.21 Zero values, zeroability and poison values

- [type.zero.def] **Zeroable** types are given in §5.1. A type containing a non-optional `*T`, `any` or function type (other than behind a slice or optional) is not zeroable.
- [type.zero.bits] The **zero value** of a zeroable type is all-bits-zero, except optional slices/strings, whose `none` has an all-ones `len`.
- [type.poison.def] Every type also has a **poison value** used only by the return placeholder `_` (§9.4):
  - for zeroable types it is the zero value;
  - for `*T` it is a pointer to the runtime's *poison header* (§14.4) with generation `0xFFFF_FFFF`, so any dereference traps (`poison`);
  - for `any` it is the poison pointer with type id 0;
  - for a function type it is the address of a runtime function that traps (`poison`) when called;
  - for an enum with no zero member it is the first member;
  - for structs, arrays and unions it is built element-wise (unions: first variant with a poison payload).
- Definite initialisation rules are in §6.5.

### 5.22 `bytes`

- [type.bytes.form] `bytes` is a predeclared type: an immutable view of a sequence of bytes, with no UTF-8 invariant. Its representation is that of `string` (§5.1, §14.2), but it is a different type from `string` and from `[]u8`: no value of either is assignable to `bytes` (E0450), and conversions are explicit (`expr.conv.bytes`). `type_info(bytes)` is `.bytes_value` (`ct.typeinfo.def`). *(It serves binary data that must not be copied or written: embedded tables, fonts and test vectors, and decoder input that may come from a string.)*
- [type.bytes.ops] `len(b)` is the byte length (`int`). `b[i]` is the byte at `i` (`u8`, bounds-checked); like a string's bytes it is not a place, so it cannot be assigned (E0477) or addressed (E0478). The bytes behind a `bytes` value are never written through any safe-code reference.
- [type.bytes.slice] `b[lo..hi]` is a `bytes` view of the same bytes; it traps (`bounds`) unless `0 ≤ lo ≤ hi ≤ len(b)`. There is no boundary check.
- [type.bytes.iter] `for x in b` iterates the bytes (`u8`); `for x, i in b` also binds the index (§8.6). `for &x` is an error (E0522).
- [type.bytes.eq] `==` and `!=` compare contents byte-wise. There are no other operators on `bytes` (E0446).
- *Note:* the zero value is the empty view; `?bytes` has the niche of `?string`. A comptime-known `bytes` is materialised like a string (`ct.materialise.ok`), which is how binary data is embedded: `FONT :: cast(bytes, #run load_font())`, where `load_font` returns an `[N]u8`.

## 6. Declarations and scope

### 6.1 Scopes

- [decl.scope.chain] From outermost: the **universe** (predeclared identifiers, Appendix A) → the **module** scope (all top-level declarations of all files of the module, including imports) → the **function** scope (parameters, and `$` parameters) → nested **block** scopes.
- [decl.scope.bindings] `if`/`while` bindings, `for` bindings and `switch` case bindings are scoped to their block or case body.
- [decl.scope.undefined] A name that is not declared in any enclosing scope is an error (E0301 at the identifier).
- [decl.scope.labels] Loop labels are in a separate namespace, visible in the labelled loop's body. A label may not repeat the label of an enclosing loop of the same function (E0507 at the label).

### 6.2 Declaration forms

| Form | Meaning | Where |
|---|---|---|
| `X :: e` | constant; type inferred | module, block |
| `X : T : e` | constant of type `T` | module, block |
| `x := e` | variable; type inferred | block |
| `x : T = e` | variable of type `T` | block |
| `x : T` | variable initialised to the zero value of `T` (must be zeroable) | block |
| `a, b := f()` | multiple variables (§8.1) | block |

- [decl.const.comptime] Constant initialisers are evaluated at compile time (§13).
- [decl.var.mutable] Variables are mutable. [decl.binding.immutable] Parameters, and `for`/`if`/`while`/`case` bindings, are immutable (§7.11).
- [decl.const.no_refs] A constant whose type contains a pointer, slice, `any` or `rawptr` (other than `string`, which is permitted) is an error (E0327 at the constant's name): constants are values in read-only static data and nothing may write through them.
- [decl.const.typed] In `X : T : e`, `e` must be assignable to `T` (E0450).
- [decl.const.inferred] In `X :: e` the constant has the type of `e` checked without an expected type; for an untyped literal expression that is its default type (`expr.untyped.default`). There are no untyped named constants: `X :: 5` is an `int`, so `y : u32 = X` is an error (E0450); write `X : u32 : 5`.
- [decl.const.value] A constant initialiser must produce exactly one value (E0463 for a call without results, E0462 for one with several).

### 6.3 Order and cycles

- [decl.order.module] Module-scope declarations are order-independent: any may refer to any other in the module.
- [decl.order.var] A block-scope variable is visible from the end of its declaration to the end of the block.
- [decl.order.const] A block-scope constant is visible from the start of its declaration (so a local function constant can recurse).
- [decl.order.cycle] A cycle in the evaluation of constants or types — a constant whose value depends on itself, a type whose definition needs its own size, alignment or completed layout, a type function used in its own definition — other than through pointer, slice or optional-pointer indirection in type definitions, is an error (E0309 at the name of the cycle's first declaration in (display path, position) order). [decl.order.cycle_uses] A declaration's evaluation needs another declaration whenever it uses it, by name or through a builtin type query (`size_of(S)`, `align_of(S)`), a composite literal `S.{…}`, a selection of a field of an `S` value (`S.{}.a`, which needs `S`'s fields) or a type-function call; a cycle formed by such uses is reported in the same way, so `S :: struct { a: [size_of(S)]u8 }` is E0309 at `S`.

### 6.4 Shadowing and uniqueness

- [decl.unique.module] Within one module scope, a name may be declared once (E0302 at the later declaration's name, in (display path, position) order). [decl.unique.import] Except that a file may repeat an import that another file of the module has: the same name, the same path STRING value, both `pub` or neither (`fmt :: import "std/fmt"` in every file that uses `fmt`). It declares nothing new; the name denotes the one module. An import that differs in any of these, or a repetition within one file, is E0302.
- [decl.unique.universe] A module-scope declaration may not use the name of a universe identifier (E0303), except that `std/core` declares `System`, `Allocator` and `NoDetail`, which the universe aliases (§18.2, §10.5), and `std/c` declares its C type aliases (`int`, `uint`, …, §14.12).
- [decl.shadow.local] A block-scope declaration, parameter, or binding **may not** use a name already declared in an enclosing block scope or the function scope of the same function, nor redeclare a name in the same block (E0304 at the new name). It **may** shadow module-scope and universe names.
- [decl.unique.params] Parameter names of one function are unique (E0305 at the second).
- [decl.blank.no_conflict] `_` declares nothing and never conflicts.

### 6.5 Definite initialisation

Definite initialisation uses declaration-site rules only; no flow analysis.

1. [decl.init.zeroable_var] A variable declared `x : T` (no initialiser) must have a zeroable `T` (E0330 at `T`).
2. [decl.init.struct_fields] A composite literal of a struct type must give a value for every field whose type is not zeroable (E0472); omitted zeroable fields are zero. A struct literal `T.{}` with no elements denotes the zero value and requires `T` zeroable (E0473).
3. [decl.init.array_all] An array literal must give all `N` elements, or none (`[N]T.{}`, zero value, requires `T` zeroable) (E0471, E0473).
4. [decl.init.alloc] Allocation always takes an initial value or requires a zeroable element type (`mem.new(a, v)`, `mem.make(a, n)` requires `is_zeroable(T)`, `mem.make_fill(a, n, v)`).
5. [decl.init.results] A function's results are produced only by `return` expressions; `_` provides a poison value on the error path (§9.4).

[decl.init.guarantee] These rules guarantee that no value of a non-zeroable type is ever observed uninitialised. [later] Flow-sensitive definite assignment may relax rule 1.

### 6.6 Tags

```
#tag lints.no_alloc
hash :: fn(s: string) -> u64 { … }

Point :: struct {
    x: f64
    #tag json.name("label")
    title: string
}
```

- [decl.tag.form] `#tag e` (`TagItem`, `syn.tag.target`) applies to the item that follows it: a module-scope constant declaration, a field, an enum member, a union variant or a case clause of a `switch` (in a quote, also to such an item of the quote). Several tags may apply to one item; their order is kept.
- [decl.tag.value] `e` is evaluated at compile time like a constant initialiser (§13.1), as part of the unit of the item's declaration (for a field, member or variant: the unit of the declaration whose type expression contains it; for a case clause: the unit of the body that contains the `switch`, in the scope of the `switch` statement, once even in a generic body checked per instantiation). Its type must be materialisable (§13.3) and not compile-time-only (`ct.only.types`) (E0912 at `e`). The tags of a constant declaration are evaluated after the declaration is complete, so they may mention it: `#tag errors.shown_by(show)` on `Detail :: struct { … }`, where `show` takes a `Detail`. A tag query (`decl.tag.inert`) that reads the tags of a declaration while they are being evaluated traps (E0901). A tag that needs a type whose definition is completed only after the tagged declaration (a literal of `S :: struct { p: P }`, in a tag of `P`) is E0907 at the tag's expression (`ct.cycle`).
- [decl.tag.alias] A tag on a constant declaration whose value is a type `T` is an error unless the declaration is `ast.decl_of(T)` (E0914 at the first tag's expression): such a tag could never be read, because `ast.type_tag` reads the tags of `ast.decl_of(T)` (`code.ast.tags`). This covers aliases (`Detail :: core.FsDetail`) and instances of type functions (`IntList :: list.List(int)`); tag the type's own declaration instead.
- [decl.tag.inert] Tags do not affect the meaning of the program. They are observable only through `ast.type_tag`, `ast.field_tag`, `ast.member_tag`, `ast.variant_tag` (§24.3) and `lint.tag` and `lint.has_tag` (§24.8; they also read the tags of a case clause), each of which yields the value of the first tag of the item whose value has the requested type, or `none`.
- *Note:* the idiom for a marker tag is a constant of an empty struct type, `pub no_alloc :: NoAlloc.{}`; a tag with data is a struct value built by a function, `json.name("label")`. Nothing runs because of a tag: macros (§24.4) and lints (§24.8) read tags when they are invoked.

## 7. Expressions

### 7.1 Literals and the expected type

#### 7.1.1 Untyped literals

[expr.untyped.def] An **untyped literal expression** is an INT, FLOAT or CHAR literal, `-` or `~` applied to one, a parenthesized one, or a binary arithmetic/bitwise operator (including `<<` and `>>`) both of whose operands are untyped literal expressions. Every expression that is not an untyped literal expression has a type. So `a : u8 = ~0` is 255 and `b : i8 = -128` fits: the expected type reaches the literal through `-` and `~` (`~` on a FLOAT or CHAR is E0446 at the `~`, as `-` on a CHAR).

#### 7.1.2 Expected type

[expr.expected.positions] These positions supply an **expected type**: the declared type in `x : T = e` and `X : T : e`; a parameter's type for a call argument (after `$` inference, §12.2); a result type for a `return` expression; a field type in a struct literal; the element type in an array literal; the left side's type in assignment `p = e` and `p op= e`; the operand type for the values of a `case` of a switch; the other operand of a binary operator or comparison when that operand is typed, except for shifts; the expected type of a shift `a << n` / `a >> n`, for an untyped `a` (`x : u8 = 1 << n` shifts a `u8`); the expected type of a unary `-` or `~` expression, for its operand (`x : u8 = ~(1 << n)` complements a `u8`). The type argument in `cast(T, e)` is *not* an expected type (the operand is typed on its own). [expr.expected.shift] The two operands of a shift supply no expected type to each other: with a typed count `n`, an untyped `a` takes the expected type of the shift (or its default type), not `n`'s type; with a typed `a`, an untyped count takes its default type `int` (`a << 300` with `a : u8` is valid and traps at run time, `type.int.shift`). If both are untyped, the shift is part of one untyped literal expression (`expr.untyped.binary`).

#### 7.1.3 Typing rule

- [expr.untyped.class] The **class** of an untyped literal expression is FLOAT if any literal in it is a FLOAT, otherwise INT if any is an INT, otherwise CHAR. Its **default type** is that of its class: `int` for INT, `f64` for FLOAT, `rune` for CHAR (so `x := 'a' + 1` is an `int`, `y := 1 + 2.0` an `f64`). It **may take** a type `T` iff every literal in it may take `T` by the rules below (fit aside: a value that does not fit is E0440 after `T` is taken). [expr.untyped.mixed] An expression of class FLOAT that contains a CHAR literal can take no type and is an error (E0445 at its first token): `1.0 + 'a'`.
- [expr.untyped.default] An untyped literal expression takes the expected type if there is one and it may take it, otherwise its default type. If the expected type is not one the literal may take by the rules below (e.g. `string` for an INT, `int` for a FLOAT, `?int` for either), the literal takes its default type instead, and the construct reports the mismatch as for any typed value: E0450 in an assignment position (`x : string = 1`), E0445 as an operand of a binary operator (`o + 1` with `o: ?int`).
- [expr.untyped.int] An INT may take any integer type, float type, `rune`, or `distinct` of these, and must be exactly representable (E0440).
- [expr.untyped.float] A FLOAT may take a float type (or a `distinct` of one) only (E0450).
- [expr.untyped.char] A CHAR may take `rune` or any integer type in which its code point fits (so `s[i] == 'a'` compares `u8` with `u8`) (E0440).
- [expr.untyped.binary] If both operands of a binary operator are untyped, the whole expression is typed as one literal: every literal in it takes the type the whole expression takes, and each operation is then evaluated at compile time in that type with its runtime semantics (so `x : u8 = 200 + 100 - 50` is an error: `200 + 100` overflows `u8`; E0441).
- [expr.untyped.fit] A literal value that does not fit its type is an error (E0440 at the first token of the literal expression: the literal together with the `-` signs and parentheses applied directly to it, so `-(-128)` in `i8` is reported at the first `-`; a `~` is an operation on its operand, evaluated in the type taken, so `~0` in `u8` is 255 and `~256` in `u8` is reported at `256`). The value of such a literal expression is exact: `-(-1)` in `u8` is 1 and fits. [expr.untyped.neg_op] A `-` applied to anything other than a literal with signs and parentheses (`-(1 + 2)`, `-~0`) is an operation in the type taken: on an unsigned type it is E0446 at the `-`, and an overflow is E0441 (`ct.known.fold`): `x : i8 = -(-128 + 0)`.
- [expr.untyped.float_value] A FLOAT literal's value is its exact decimal value rounded once to the float type it takes (`lex.float.round`), not by way of another float type; its value does not fit (E0440) iff that rounding gives an infinity — its magnitude is at least the type's largest finite value plus half an ulp (`x : f32 = 3.4028235e38` fits, `x : f32 = 1e39` does not). Underflow is not an error: the value rounds to a subnormal or to zero. There are no exact (arbitrary-precision) float constants: every operation of an untyped float expression is an IEEE operation in the type taken (`expr.untyped.binary`), so `0.1 + 0.2 == 0.3` is `false` in `f64`.
- [expr.named_const.typed] Named constants are typed (`N :: 10` has type `int`); write `N : u8 : 10` for another type.

#### 7.1.4 The implicit conversions

[expr.conv.implicit] These are the only implicit conversions: (1) untyped literal typing above; (2) a value of type `T` where `?T` is expected is wrapped; (3) `none` where `?T` is expected; (4) the return placeholder `_` (§9.4); (5) an argument of type `T` (not itself `any`) for a `..any` variadic parameter becomes an `any` referencing a caller-owned temporary copy (§9.7).

- [expr.assignable] A value of type `S` is **assignable** to type `T` iff `S` and `T` are identical or one of the implicit conversions applies. A value that is not assignable to the type its position requires is an error (E0450 at the first token of the value).

### 7.2 Identifiers and selection

[expr.select.kinds] `x.f` is resolved by the kind of `x`:

| `x` is | `x.f` means |
|---|---|
| a module | the module's declaration `f`; must be `pub` unless in the same module (E0312, E0313) |
| a struct value or place, or `*S` | field `f` (auto-deref one level); must be `pub` or in the declaring module (E0453, E0314) |
| a union value, or `*U` | `?P` copy of variant `f`'s payload (§5.13) |
| an enum type `E` | the member `E.f` (E0453) |
| a union type `U` | the variant constructor `U.f` (call it with the payload, or use bare for payloadless) (E0453) |

Selection errors are located at the selected IDENT.

- [expr.select.none] Selecting from a value of any other type is an error (E0453).
- [expr.select.module_only] A module name may appear only as the left operand of `.` (E0311). [expr.select.type_names] Type names may appear wherever an expression of type `type` is valid.

### 7.3 Implicit selectors

- [expr.implicit.expected] `.m` (and `.m(payload)`) require an expected type that is an enum, union, or optional of one (E0451 at the `.`), and denote that type's member or variant `m` (E0453 at `m`).

### 7.4 Indexing

- [expr.index.types] `a[i]` where `a` is `[N]T`, `*[N]T`, `[]T` or `string` (E0456); `i` may have any integer type (E0457).
- [expr.index.trap] Indexing traps (`bounds`) unless `0 ≤ i < len(a)`.
- [expr.index.place] For arrays and slices the result is a place of type `T` (an array place only if `a` is one, §7.11); for strings, a non-place `u8`.

### 7.5 Slicing

- [expr.slice.types] `a[lo..hi]`, `a[..hi]`, `a[lo..]`, `a[..]` (missing `lo` = 0, missing `hi` = `len(a)`), where `a` is `[]T`, `string`, `*[N]T`, or an array **place** (E0456; an array that is not a place: E0458). Slicing an array place makes a local array boxed (§14.6). Bounds have any integer type (E0457).
- [expr.slice.trap] Slicing traps (`bounds`) unless `0 ≤ lo ≤ hi ≤ len(a)` (plus the boundary rule for strings, `type.string.slice`).
- [expr.slice.result] The result is `[]T` (`string` for strings) and shares memory with `a`. [expr.slice.nocheck] Slicing does not access memory and so performs no generation check.

### 7.6 Calls

- [expr.call.callee] In `f(a1, …, an)`, `f` is a function value, a builtin, a type function or generic function, or a union variant constructor; calling a value of any other type is an error (E0459 at the callee).
- [expr.call.args] The arguments match the parameters positionally, excluding parameters inferred from types (`x: $T` binds `T` — §12.2), and must be assignable to the parameter types (E0450 at the argument). Too many arguments is an error (E0460 at the first excess argument); too few is an error (E0461 at the callee).
- [expr.call.results] A call to a function with 0 results is a statement only (E0463 if used as a value). A call with 1 result is an expression of that type. A call with ≥ 2 results may appear only as the entire right side of `:=` or `=` with that many left elements (a call of an error function also with one more, `err.detail.bind`), as the entire operand list of `return` in a function with identical result types, or as a statement (§8.3) (E0462 elsewhere, at the call).
- [expr.call.unsafe] A call to an `unsafe fn` is permitted only in an unsafe context (§14.9; E0701 at the call).
- [expr.call.order] In checking order (`diag.report.per_unit`) a call is checked as: the callee; then the call's own conditions that do not depend on the arguments, in this order — the callee is callable (E0459, E0464), a call through a function value in a pure context (E0603), a `#foreign` function at compile time (E0904), an unsafe call outside an unsafe context (E0701); then the arguments from left to right (the first excess argument is E0460 when it is reached, and is not checked itself); then E0461. For a call of a generic function the arguments are checked during inference (§12.2), before E0701.
- Calls to variadic functions are described in §9.7.
- [expr.call.type_conv] A call whose callee is a type (not a type function) is an error (E0464): conversions are written `cast(T, x)`.
- [expr.call.builtin_value] A builtin may only be called; using its name as a value is an error (E0465).

### 7.7 Composite literals

`T.{ … }` or, with an expected type, `.{ … }`.

- [expr.lit.untyped] `.{ … }` without an expected type is an error (E0451 at `.{`).
- [expr.lit.struct] **Struct:** elements must all be `field = value` (E0469 at the first positional element); each field at most once (E0470 at the second); fields must exist (E0453 at the field name). Omitted fields are zero (`decl.init.struct_fields`).
- [expr.lit.struct_internal] Outside the declaring module, a non-empty literal of a struct with any non-`pub` field is an error (E0315).
- [expr.lit.array] **Array:** elements are positional (E0469 at the first `name = value` element); exactly `N` of them, or none (E0471). `[_]T.{…}` takes `N` from the element count.
- [expr.lit.empty] **Empty literal** `T.{}` is the zero value of any zeroable `T` (including slices, strings, optionals, enums with a zero member, zeroable unions); for a non-zeroable `T` it is an error (E0473).
- [expr.lit.other] A non-empty literal of any type other than a struct or array is an error (E0475), except as below; for a union it is E0474 (unions are built with variant constructors, §5.13).
- [expr.lit.optional] **Expected optional:** with an expected type `?T`, `.{}` is the zero value of `?T` (`none`), and a non-empty `.{ … }` is a literal of `T`, which is then wrapped (§7.1.4).
- [expr.lit.value] Literals are values (not places); `&T.{…}` is an error (E0478).

The primary location of E0471–E0475 is the first token of the literal (the type, or `.{`).

### 7.8 Operators

[expr.op.types] Operand types and results:

| Operator | Operand types | Result |
|---|---|---|
| `+ - * /` | same integer or float type | same |
| `%` | same integer type | same |
| `+% -% *%` | same integer type | same |
| `& \| ^` | same integer type | same |
| `<< >>` | integer, integer | left type |
| unary `-` | signed integer or float | same |
| unary `~` | integer | same |
| `!` `&&` `\|\|` | `bool` | `bool` |
| `== !=` | same type: number, `bool`, `rune`, enum, `Error`, `string`, pointer, `any`, function, `rawptr`, `type`; or `?T` against `none` | `bool` |
| `< <= > >=` | same integer, float or `rune` type | `bool` |
| unary `&` | a place (§7.11) | `*T` |

- [expr.op.mismatch] Operands of different types (after literal typing) where the table requires the same type are an error (E0445 at the first token of the binary expression).
- [expr.op.undefined] An operand type the table does not allow is an error (E0446 at the first token of the operator expression; for a prefix operator, the operator).
- [expr.op.order] In checking order (`diag.report.per_unit`) an operator expression is checked after its operands: first the operands, left to right — each including the folding of its comptime-known value (`ct.known.fold`) and the fit of its literals (`expr.untyped.fit`) —, then the operator's own conditions (E0445, E0446, the fold of its own value). So with `x : u8 = -(255 + 1)` the unit's first error is E0441 at `255` (the operand overflows), not E0446 at `-`; with `- -(1 + 0)` in `u8` it is E0446 at the inner `-`; with `-cast(u8, 300)` it is E0443 at `cast`.
- [expr.addr.place] `&p` where `p` is a place of type `T` yields a `*T` sharing `p`'s allocation header (§14.5). [expr.addr.forbidden] It is an error (E0478 at the operand) on: parameters, constants, `for`/`if`/`while`/`case` bindings, string bytes, union or optional payloads, literals, call results and any other non-place.

### 7.9 Conversions

[expr.conv.table] All conversions are explicit builtin calls; none happen implicitly (except §7.1.4). Any pair not listed is an error (E0467 at the value argument).

| Call | Permitted | Behaviour |
|---|---|---|
| `cast(T, x)` | integer ↔ integer | traps (`cast`) if the value does not fit |
| | integer → float | rounds to nearest-even, never traps |
| | float → integer | truncates toward zero; traps if NaN or out of range |
| | float ↔ float | rounds to nearest-even (overflow gives ±inf) |
| | integer ↔ enum | to enum: traps if not a member's value; from enum: traps if it does not fit |
| | integer ↔ `rune` | to rune: traps if not a scalar value; from rune: traps if it does not fit |
| | `bool` → integer | `0` / `1` |
| | `distinct T` ↔ `T` | no check |
| | `rawptr` ↔ `uint` | **unsafe only** (E0702) |
| | `string` → `bytes` | a view of the same bytes; no check |
| | `[N]u8` → `bytes` | the array must be comptime-known (E0486); its bytes become static data (§14.4) |
| | `bytes` ↔ `[]u8` | a view of the same bytes; **unsafe only** (E0702) |
| `truncate(T, x)` | integer → narrower or equal integer | keeps the low bits |
| `bitcast(T, x)` | between `f32`/`i32`/`u32`, or between `f64`/`i64`/`u64` | reinterprets bits |
| `to_any(p)` | `*T` → `any` | references `p.*`; records `type_id(T)` |
| `from_any(T, a)` | `any` → `*T` | traps (`any type`) if the recorded type id is not `type_id(T)` |

- [expr.conv.bytes] The `bytes` rows: `cast(bytes, s)` of a string costs nothing and keeps `s`'s allocation alive like any view. A `bytes` made from a `[]u8` must not be written through the slice while the view is in use, and a `[]u8` made from a `bytes` must not be written through at all; both are therefore unsafe. There is no cast from `bytes` to `string`, since the bytes may not be valid UTF-8 (E0467); a validating view belongs in `std/str`.
- [expr.conv.cast_identity] `cast(T, x)` where `x` already has type `T` is permitted and is the identity. *(It also covers the `distinct` row.)*

### 7.10 Evaluation order

- [expr.order.ltr] Evaluation is strictly left to right: the callee before the arguments; arguments in order; left operand before right operand. [expr.order.short] `&&`/`||` short-circuit.
- [expr.order.checks] All implicit checks (bounds, generation, overflow) are performed at the moment of the access or operation they guard — so `a[i] = f()` evaluates `a`, then `i`, then `f()`, and only then checks `i` against `len(a)` and the generation of `a`, and stores.

### 7.11 Places

- [expr.place.def] A **place** is a memory location that can be assigned and addressed:
  - a local variable (not a parameter, constant or binding);
  - `p.*` for a pointer `p`;
  - `x.f` where `x` is a struct place or a pointer to a struct;
  - `a[i]` where `a` is a slice (always a place, whatever expression produced the slice), an array place, or `*[N]T`.
- [expr.place.assign] Assignment requires a place (E0477 at the first token of the target). `string` bytes, function results, literals, constants, parameters, bindings and union/optional payload copies are not places.

### 7.12 Observable behaviour

- [obs.effect.def] An **observable effect** is: a call through a function value (this includes every capability operation: output, input, file access, allocation, the clock), a call to a `#foreign` function, and the entry and exit of a parallel statement (§15). Writes to instrumentation buffers (§23) are not observable effects.
- [obs.behaviour.def] The **observable behaviour** of an execution is (1) the sequence of observable effects it performs, each with its callee and the values of its arguments, including the contents of all memory reachable from the arguments at the moment of the call; and (2) how it ends: the exit status returned by `main`, or a trap together with its **trap report** (§17.2) without the backtrace section.
- [obs.behaviour.same] Every conforming implementation — the interpreter, the `c` target and the native targets, at every optimisation level — must produce the same observable behaviour for the same program, flags and inputs (the values returned by effects), except where §17.3 says a part of a trap report is implementation-defined.
- [obs.unobservable] Timing, memory addresses, the amount of memory used, instrumentation output and backtraces are not observable.

### 7.13 Permitted optimisations

The following transformations are always permitted because they cannot change observable behaviour. Anything else must be proven not to change it.

1. [opt.byref.hidden] **Hidden pass-by-reference.** An argument may be passed by a hidden reference to the caller's storage instead of by copy if the argument is a temporary, a parameter, or a local variable that is not boxed (§14.6) — such storage cannot be reached by any reference, so the callee cannot observe the difference — **or** the callee is pure (§9.8), since a pure function writes nothing through references. Otherwise (a boxed local, or a value read from memory through a reference, passed to an impure callee) the value is copied. (Parameters are immutable and not addressable, so the callee can never write to the storage either.)
2. [opt.result.location] **Result location.** A call's results may be written directly into the caller's destination instead of through a temporary if the destination is a temporary or a non-boxed local and it is not also passed by hidden reference to the same call; otherwise the results go through a temporary and are then stored.
3. [opt.inline.allowed] **Inlining** is always permitted. There are no inlining attributes ([later] possibly `#inline` / `#noinline` hints). [opt.inline.reports] An inlined call must preserve the trap report — kind, message, source location and function name; a `requires` violation still reports the clause and blames the call site, an `ensures` violation blames the callee — and the order of observable effects.
4. [opt.trap.motion] **Trap motion.** Checks may be moved, merged, hoisted out of loops or removed when proven to pass, and a trap may be raised earlier or later than its source position, but never across an observable effect, and the report is always that of the trap source-order execution would raise first. Precisely: if executing the program in source order performs effects `e1 … en` and then traps with report `R`, the optimised program performs exactly `e1 … en` (with the same arguments) and then traps with report `R`; if source order does not trap, neither does the optimised program. So a value that would have trapped (an overflowed integer, an out-of-bounds index) can never reach an effect.
5. [opt.assert.facts] **Asserts as facts.** After `assert(c)` (and an enabled `audit`, `requires` or `ensures`) the optimiser may assume `c` (§16). Disabled audits are never assumed.
6. [opt.ct.branchfree] [later] **No new branches on data.** An optimisation never turns integer code without branches or data-dependent memory accesses into code with them (true of the current backends), and the constant-time intrinsics of `std/crypto/ct` ([later]: `ct.select`, `ct.eq`) are lowered without branches; this is what constant-time library code relies on (std-plan L10; the TLS design note decides the rest).
7. [opt.check.dominated] **Redundant generation checks.** A generation check may be removed when an earlier check of the same reference's header and generation dominates it with no intervening operation that can change a generation (a call that may free or reset, or a frame exit).
8. [opt.trace] **Error traces.** An optimisation must not change what `errors.trace` returns. Inlining keeps the records of the inlined function, with their sites (`opt.inline.reports`). A call that may reach a trace operation is not removed, duplicated, merged or reordered with any other such call unless it is proven to push nothing. Sources and handlers are determined on the program as written, after macro expansion. (§10.4)

## 8. Statements

### 8.1 Declarations and assignment

- [stmt.define.multi] `a, b := e1, e2` and `a, b := f()`: the right side supplies exactly as many values as there are left identifiers, where a call of an error function with N results supplies N or N + 1 values (`err.detail.bind`) (E0526 at the first left expression).
- [stmt.define.reuse] Identifiers already declared **in the same block** are assigned (their types must match, E0450); the others are declared. [stmt.define.new] At least one identifier must be new (`_` does not count) (E0525 at the first left expression). [stmt.define.enclosing] An identifier declared in an *enclosing* block may not appear (that would be shadowing, `decl.shadow.local`, E0304).
- [stmt.assign.order] `p = e`; `p1, p2 = e1, e2`; `p1, p2 = f()`: evaluate the left places' operands left to right, then the right side left to right, then store left to right (each store performing its checks, §7.10). So `a, b = b, a` swaps. [stmt.assign.count] The number of places and values must match, where a call of an error function with N results supplies N or N + 1 values (`err.detail.bind`) (E0526).
- [stmt.assign.compound] `p op= e` evaluates `p` once and is otherwise `p = p op e`; a trap of `op` is located at the first token of the statement.
- [stmt.assign.discard] `_ = e` and `_, x = f()` discard values.

### 8.2 Error results may not be ignored

A value of type `Error` produced by a call may not be silently dropped:

- [stmt.error.ignored_call] a call used as a statement (§8.3) whose results include an `Error` is an error (E0501 at the call);
- [stmt.error.unread_var] a block-scope variable of type `Error` that is never read is an error (E0502 at the variable's name in its declaration).

Discard explicitly with `_` (`_ = io.write_str(w, s)`, `n, _ := f()`).

### 8.3 Expression statements

[stmt.expr.call] The only expression permitted as a statement is a call (E0210). Its results, if any, are discarded, subject to §8.2. An `#insert` and a macro invocation (§24.4) are permitted as statements too; they are spliced by `macro.splice.category`. So is an `Unquote` in a `Quote` (§24.2).

### 8.4 `if` and `while`

- [stmt.if.bool] In `if c { … } else if d { … } else { … }`, `c` and `d` must be `bool` (E0503 at the condition).
- [stmt.if.unwrap] In `if v := e { … } else { … }`, `e` must have type `?T` (E0504 at `e`); if it holds a value, `v: T` (a copy, immutable) is bound in the then-block. It is not visible in `else`.
- [stmt.if.static] When the condition of an `if` (or of an `else if`) is comptime-known (§13.2), only the branch it selects is part of the program: the other branches are statically unreachable (`stmt.reach.static`) and are checked as that rule says; nothing in them is **reachable** — they are never executed, and what they use does not count as used for `mem.target.native_foreign` and `std.raw.syscall`. For `if v := e` with a comptime-known `e`, the branch is selected by whether `e` holds a value, and `v` is a constant if `e` depends on a compile-time parameter (`ct.dep.param`). This is how code is selected per target (`build_option("target")`, `ct.build.target`): `if build_option("target") == "linux-aarch64" { … } else { … }` checks both versions on every target and builds only one.
- [stmt.reach.static] Code is **statically unreachable** if it is one of these:
  - a branch of an `if` or `if v := e`, or a clause of a `switch`, that a comptime-known condition or operand does not select (`stmt.if.static`, `stmt.switch.static`);
  - a statement after a selected branch or clause that cannot complete normally (`stmt.term.def`), or that ends in `break` or `continue`;
  - a statement after a trap statement (`ct.trap.stmt`);
  - the right operand of `&&`/`||` whose comptime-known left operand decides it;
  - the branches, clauses and right operand of a trap statement whose condition or operand is not comptime-known only because of an unfolded dependent fold (`ct.trap.dep`).

  Statically unreachable code is never executed. How it is checked depends on where it is:
  - **In instantiations** it is not checked (`generic.body.reach`).
  - **In non-generic bodies and definition checks** (`generic.def.check`) it is checked as any code is, compile-time evaluations included, with one exception: a trapping fold, a trapping evaluation or a violated clause in it is not reported; the affected expression or declaration absorbs without further errors.
  - **Reads:** a mention of a variable in statically unreachable code of an instantiation, or after a trap statement, counts as a read for `stmt.error.unread_var` (E0502).

  What statically unreachable code uses does not make its function compile-time-only (`ct.only.fn`, `ct.only.body`).

  ```
  f :: fn($N: int) -> int {
      if N > 0 { return 100 / N }     // f(0): the branch is statically unreachable
      return 0
  }
  ```
- [stmt.while.loop] `while c { … }` repeats while `c` is true (`c` is `bool`, E0503). [stmt.while.unwrap] `while v := e { … }` evaluates `e` (type `?T`, E0504) before each iteration and runs the body with `v` bound while it holds a value. An infinite loop is `while true { … }`.

### 8.5 Labels, `break`, `continue`

- [stmt.break.target] `break` / `continue` without a label refer to the innermost enclosing `for` or `while` of the same function (a `switch` is not a target); outside any loop they are errors (E0505 at the keyword).
- [stmt.break.label] With a label, they refer to the labelled loop, which must enclose the statement in the same function (E0506 at the label).
- [stmt.break.defer] `break`/`continue` may not leave a `defer` body (E0508 at the keyword).
- [stmt.break.parallel] `break` may not leave a `parallel for` body, and `continue` may not target a loop outside it [later] (E0550); `continue` in a `parallel for` body ends the iteration.

### 8.6 `for`

[stmt.for.forms] The forms:

| Form | Iterates | Bindings |
|---|---|---|
| `for i in a..b` | integers `a ≤ i < b` | `i` has the common type of `a`,`b` (integer); no iterations if `a ≥ b` |
| `for x in s` / `for x, i in s` | elements of an array, `*[N]T` or slice | `x: T` copy; `i: int` index |
| `for &x in s` / `for &x, i in s` | elements of a slice, `*[N]T` or array place | `x: *T` to the element |
| `for c in str` / `for c, i in str` | runes of a string | `c: rune`; `i: int` byte offset |

- [stmt.for.range_types] Range bounds must be integers of the same type after literal typing (E0524 at the offending bound). A range loop has only one binding (E0523 at the second).
- [stmt.for.seq_types] Any other sequence type is an error (E0521 at the sequence expression).
- [stmt.for.ref] `for &x` requires a slice, `*[N]T` or array place (E0522 at the sequence expression); it is an error on ranges, strings and `bytes`.
- [stmt.for.once] The range bounds, the slice or string header, or the address of the array place, are evaluated **once** before the first iteration; assignments to the source variable inside the loop do not change the iteration. An array that is not a place (a constant, a call result) is evaluated once into a hidden temporary.
- [stmt.for.bindings] Bindings are immutable and are fresh in each iteration. `_` may be used for either binding.
- [stmt.for.checks] Element access performs the usual checks at each iteration (generation; bounds are implied by the loop); a trap there is located at the first token of the sequence expression.

### 8.7 `switch`

```
switch e {
case v1, v2:  stmts
case .variant(p): stmts
else: stmts
}
```

- [stmt.switch.types] The operand type must be an integer type, `rune`, `bool`, an enum, `Error`, a union, a pointer to a union (auto-deref), or `any` (a *type switch*) (E0514 at the operand). [later] `string`.
- [stmt.switch.values] For non-union operands, each case value is a comptime-known (E0486) value assignable to the operand type (E0450) (enum members may be written `.m`). [stmt.switch.dup] Duplicate values are an error (E0515 at the duplicate).
- [stmt.switch.union] For union operands, each case is `.v` (payloadless or payload ignored), `.v(name)` binding an immutable **copy** of the payload (`_` to ignore), or a list `.a, .b` of variants without bindings (E0519 for any other form, or a binding on a payloadless variant, or a binding in a list). Each variant at most once (E0515).
- [stmt.switch.any] For `any` operands, each case is `T(name)` or `T`, where `T` is a type expression (written as a call; parenthesize compound types: `case ([]u8)(b):`). The case matches if the dynamic type id is `type_id(T)`; `name` is bound to an immutable **copy** of the referenced value (generation-checked load). A list of types without bindings is allowed (E0520 for other forms). Each type at most once (`int` and `i64` are the same type; E0515).
- [stmt.switch.static] When a `switch` operand is comptime-known, the clause it selects (the clause with the operand's value or variant, else the `else` clause) is the only one that is part of the program: the others are statically unreachable (`stmt.reach.static`). The clause's binding is a constant if the operand depends on a compile-time parameter (`ct.dep.param`).
- [stmt.switch.exhaustive] A switch on an enum, union or `bool` must cover every member/variant/value or have an `else` clause; a switch on any other type must have an `else` clause (E0516 at `switch`).
- [stmt.switch.one_else] At most one `else` clause (E0517 at the second).
- [stmt.switch.error_operand] If the operand has an error (§0.4), the switch is not an error in itself: it counts as exhaustive (so `stmt.term.def` and E0513 depend only on its clause bodies), and E0514, E0515, E0516 and the checks of case values against the operand type are not reported for it.
- [stmt.switch.no_fallthrough] Exactly one clause runs; there is no fallthrough. An empty clause body does nothing.

### 8.8 `defer`

- [stmt.defer.scope] `defer S` (a block or a simple statement) schedules `S` to run when control leaves the **enclosing block**, by any path: falling off the end, `break`, `continue` or `return`. Multiple defers in a block run in reverse order of their execution.
- [stmt.defer.reached] A `defer` runs only if control reached it. Defers are lowered statically onto every exit path; there is no runtime allocation.
- [stmt.defer.no_return] `S` may not contain `return` (E0510), nor `break`/`continue` that would leave `S` (E0508).
- [stmt.defer.return_order] On `return`: the return expressions are evaluated first, then the defers of all blocks being left run (innermost first), then `ensures` clauses are checked (§9.5).
- [stmt.defer.trap] Traps do not run defers (§17).

### 8.9 `return`

- [stmt.return.count] `return` with no expressions in a function without results; otherwise exactly one expression per result, plus an optional detail operand in an error function (`err.detail.return`), or a single call returning exactly the result types (`err.detail.forward`) (E0511 at `return`). [stmt.return.call_types] A single call operand must return exactly the function's result types (E0512 at the call). See §9.4 for `_`.

### 8.10 Terminating statements and missing returns

- [stmt.term.def] A statement **terminates** if it is: `return`; a call to `panic`; a block (including an `unsafe` block and an `#unchecked` block) whose last non-empty statement terminates; an `if` with an `else` where both branches terminate; a `while true` loop containing no `break` that targets it; a `switch` that is exhaustive (or has `else`) and every clause body terminates; a trap statement (`ct.trap.stmt`). In an instantiation, a block whose end is statically unreachable (`stmt.reach.static`) also terminates: the branches and clauses its static selections exclude are not checked there.
- [stmt.term.missing] A function with results whose body does not terminate is an error (E0513 at the closing `}` of the body).

### 8.11 `unsafe` and `#unchecked` blocks

[stmt.unsafe.block] `unsafe { … }` makes its body an unsafe context (§14.9). `#unchecked { … }` [later] removes implicit checks in its body (§14.10). Neither introduces anything else; both are ordinary blocks for scoping and `defer`.

### 8.12 The `else` clause

```
x := parse(s) else err { return _, err }                 // an error function's call
x := parse(s) else err, d { return _, err, .x(d) }       // with its detail
x, y = pair() else { return 1 }                           // the error is not needed
list.push(&l, a, n) else err { return err }              // a call statement
comma := str.find(s, ",") else { return _, NoComma }     // an optional
x := parse(s) else return                                  // passes the error and detail up
x := parse(s) else return .x                               // … wrapping the detail in variant x
```

A define, an assignment with one right expression and a call statement may end with an `else` clause (`OrElse`, §3.2). The clause is a guard: when the right side fails, its block runs and must leave; otherwise the statement stores as without the clause. The form `else return` has no block: it returns the error to the caller.

- [stmt.else.error] If the right side is a call of an error function (§10.5) with N results, the left side has N − 1 elements (a call statement has none, so N = 1) (E0526 at the first left expression; for a call statement at the call). The call runs. If its `Error` result is `ok`, the N − 1 other results are stored as by `:=` or `=` (`stmt.define.reuse`, `stmt.define.new`, `stmt.assign.order` and `expr.assignable` unchanged). Otherwise nothing is stored and the block runs; the first name after `else`, if any, is bound to the `Error` and the second, if any, to the call's detail result (`err.detail.bind`: the detail is received only when the second name is present and not `_`).
- [stmt.else.optional] Otherwise the right side must have type `?T` (E0504 at it) and the left side has one element (E0526), which receives the `T` (an exact type match, E0450). If the value is `none`, nothing is stored and the block runs. No names may follow `else` (E0528 at the first).
- [stmt.else.leaves] The block must not complete normally: it terminates (`stmt.term.def`) or its last statement is a `break` or `continue` (E0527 at `else`). So the left side's names are always initialised after the statement. The statement itself does not terminate.
- [stmt.else.scope] The names after `else` are block-scope variables of the clause's block, visible in it only (`_` declares nothing). `decl.shadow.local` applies to them (E0304). Nothing is declared in the enclosing scope by the clause, so sibling clauses may use the same names; the new variables of a define are declared after the statement and are not visible in the block.
- [stmt.else.must_use] `stmt.error.unread_var` applies to the error name (E0502 if the block never reads it: write `else {` instead). The clause handles the error for `stmt.error.ignored_call`.
- [stmt.else.order] Evaluation: as `:=` or `=` without the clause (for `=`, the left places' operands first), then the test, then either the stores or the block. In checking order (`diag.report.per_unit`) the statement is checked as: its left side, the right side, the names (E0528, E0304), the block, then E0527 and E0502.
- [stmt.else.return] `S else return` is permitted where `S else err, d { … }` is (`stmt.else.error`): only on a call of an error function (E0504 at the right side otherwise, for an optional too: there is no error to return), and only in an error function (E0613 at `return`; so not in `main`, in a test or in a function whose last result is not `Error`). It is E0510 in a `defer` body and [later] E0550 in a `parallel` body. When the call's error `e` is `ok`, the statement stores as `stmt.else.error` says. Otherwise nothing is stored and the statement executes `return _, …, _, e, d`, with a `_` for each result before the `Error` (`fn.placeholder.where`) and `d` the call's detail result. The detail is passed as by `err.detail.forward`: it is the call's when the two detail types are identical, otherwise the zero value, and E0512 at the call when the detail types differ and neither is `NoDetail`. `stmt.else.leaves` holds trivially. For traces (§10.4), the implied `return` reads the handled error (`err.trace.source` 3), and its site is the `return` keyword.
- [stmt.else.return_variant] In `S else return .v`, the enclosing function's detail type must be a union type with a variant `v` (E0532 at `v`) whose payload type is the call's detail type, and the returned detail is `.v(d)`. When the call's detail type is `NoDetail`, `v` may instead be payloadless, and the returned detail is `.v`. Any other payload is E0533 at `v` (when the two detail types are identical, write plain `else return`).

The two forms are shorthand for a block, written out:

```
x := parse(s) else return        // x := parse(s) else err, d { return _, err, d }
x := parse(s) else return .x     // x := parse(s) else err, d { return _, err, .x(d) }
check(x) else return .no_memory  // check(x) else err { return err, .no_memory }   (check: NoDetail)
```

(The first line is literal only when the detail types are identical; with `NoDetail` on either side the detail is the zero value, as for `return f()`.) `else return .red` is not `return .red`: the error returned is always the call's.

## 9. Functions and contracts

### 9.1 Declaration

```
name :: fn(p1: T1, p2: T2) -> (r1: R1, r2: R2)
    requires P
    ensures  Q
{
    body
}
```

[fn.decl.const] A function is a constant whose value is a function literal. Functions may be declared at module or block scope.

### 9.2 Parameters

- [fn.param.names] Each parameter has a name and a type. Names are unique (E0305). `$` marks compile-time parameters (§12).
- [fn.param.immutable] Parameters are **immutable** and **cannot be addressed** (E0477, E0478). To mutate or take the address of a parameter's value, copy it into a local.
- [fn.param.byvalue] Arguments are passed **by value** (copied). Mutation through a callee is done by passing a pointer. When the implementation may pass by hidden reference instead is defined in §7.13.

### 9.3 Results

- [fn.result.names] A function has zero or more results. Results are either all named or all unnamed (`syn.results.all_or_none`). Result names are **not** variables: they exist only so that `ensures` clauses can refer to the returned values. A named last result `err: Error(D)` names the error; the detail result (§10.5) has no name and cannot appear in `ensures`. [fn.result.unique] Result names are unique and differ from parameter names (E0616 at the result name).
- [fn.result.abi] The internal calling convention is implementation-defined; the C ABI is used only for `#foreign` and `#export` functions (§14.12).

### 9.4 The return placeholder `_`

- [fn.placeholder.where] In `return e1, …, en`, an operand may be `_`, meaning the poison value of that result's type (§5.21). It is permitted only in a function whose **last result has type `Error`**, and only for results other than the last (E0613 at the `_`).
- [fn.placeholder.not_ok] When a `return` has a `_` operand, its operand for the last result (the error operand) must not be the literal `ok` (E0614 at `ok`).
- *Note:* "last result of type `Error`" here, in `fn.ensures.error_fn` and in `stmt.error.ignored_call` includes a last result written `Error(D)` (§10.5), whose type is `Error`.
- [fn.placeholder.trap] At runtime, if a `return` containing `_` executes with an `ok` error value, it traps (`placeholder`, located at `return`). This is the only way to "return nothing" for a non-zeroable result on the error path.

### 9.5 Contracts

- [fn.requires.eval] `requires E` — precondition. Evaluated in order on entry, after parameters are bound. A violation traps (`requires`) and blames the **caller**: the report shows the clause and the call site (§17.2).
- [fn.ensures.eval] `ensures E` — postcondition. Evaluated in order on every `return`, after defers ran, with result names bound to the returned values. A violation traps (`ensures`) and blames the **callee**.
- [fn.contract.bool] A contract expression must be `bool` (E0601 at its first token).
- [fn.old.where] `old(e)` may appear only inside `ensures` (E0605 at `old`). `e` is evaluated on entry, after the `requires` clauses, and its value saved (a shallow copy: `old(s.items)` saves the slice header, not the elements). [fn.old.operand] `e` may not refer to result names or contain `old` (E0606 at the offending name or inner `old`).
- [fn.ensures.error_fn] **Error functions:** if the function's last result is `Error`, `ensures` clauses are evaluated only on returns whose error is `ok`.
- [fn.contract.audit] `requires audit E` / `ensures audit E` are evaluated only when audits are enabled (§20). Disabled clauses are not evaluated and never assumed.
- [fn.requires.ct_params] **Compile-time clauses:** a `requires` clause that mentions only `$` parameters and comptime-known values is evaluated at instantiation; a violation is a compile error at the call (E0607 at the first token of the call, §12.4).
- [fn.requires.ct_audit] `requires audit` clauses are never evaluated at compile time — neither as compile-time clauses (`fn.requires.ct_params`) nor as constant-argument clauses (`fn.requires.const_args`), whether or not audits are enabled; they are only checked at run time when audits are enabled (`fn.contract.audit`).
- [fn.requires.const_args] **Constant-argument clauses:** at a direct call (not through a function value), a `requires` clause all of whose referenced parameters receive comptime-known arguments is evaluated at compile time; a violation is a compile error at the call site, even if the call is never executed (E0608 at the first token of the call), except that the rule applies only in statically reachable code (`stmt.reach.static`), and a violation in a call that depends on the caller's compile-time parameters is a dependent trap (`ct.trap.dep`). For this rule `len(xs)` of a variadic parameter receiving a listed (not spread) argument list is comptime-known; the arguments themselves are not. [fn.requires.const_limit] An evaluation exceeding `limit.ct.clause`, or one that traps, leaves the clause to the runtime check (deterministically). This is how `fmt.print` checks its format string (§18.4). [fn.requires.const_calls] The evaluation is compile-time execution (§13): a clause that calls functions (necessarily pure ones, `fn.contract.pure`) is evaluated by executing them, and a violation is E0608 like any other; only `fn.requires.const_limit` leaves a clause to the run-time check.
- [fn.contract.pure] **Purity:** a contract expression (and the condition and message arguments of `assert`/`audit`) is *pure*: it may call only **pure functions** (§9.8; E0602 at the call) and builtins (`panic` excluded, E0604), and may not call through a function value (E0603). (Assignment is a statement, so an expression cannot assign.) Since every capability operation is a call through a function value, contracts can perform neither allocation nor I/O; and since pure functions write only their own locals, a contract cannot change state the program observes.
- [fn.contract.indirect] Calls through function values check the callee's contracts too.
- [fn.requires.main] For `main` and test functions (called by the runtime) the `requires` report has no "called from" line (§17.2).

### 9.6 Function literals

- [fn.literal.scope] A function literal may refer to its own parameters and locals, to module-scope and universe names, and to comptime-known names of enclosing scopes (block-scope constants, `$` parameters of an enclosing generic function).
- [fn.literal.no_capture] Referring to a runtime local or parameter of an enclosing function is an error (E0323 at the identifier). Function literals therefore never allocate.
- [fn.literal.generic] A generic function literal (one with `$` parameters) must be the entire value of a constant declaration (E0808 at `fn`), and a block-scope one sees only what `generic.local.scope` allows.

### 9.7 Variadic functions

```
pub print :: fn(w: *Writer, format: string, args: ..any) -> Error
sum       :: fn(xs: ..int) -> int
```

- [fn.variadic.last] Only the **last** parameter may be variadic, written `name: ..T` (E0615 at the `..`). [fn.variadic.not_ct] It may not be a `$` parameter itself and `T` may not be `type` (E0615 at the `..`), but `T` may mention inferred variables (`xs: ..$T`).
- [fn.variadic.slice] Inside the callee `name` has type `[]T`. A variadic function's type is written the same way (`fn(xs: ..int) -> int`) and is distinct from `fn(xs: []int) -> int`.
- [fn.variadic.listing] **Listing:** `sum(1, 2, 3)` — the arguments after the fixed parameters (zero or more) are each typed with expected type `T` and stored, in order, into a hidden array temporary in the **caller**; the callee receives a slice of it (the empty slice for zero arguments). The temporary is a boxed local of the caller (§14.6), one per call site, so the slice is valid for the rest of the caller's invocation and may escape safely; it is overwritten each time that call site executes.
- [fn.variadic.spread] **Spreading:** `sum(..xs)` with `xs: []T` passes `xs` itself (no copy). [fn.variadic.spread_rules] A spread must be the last argument, of a call to a variadic function, and the only argument for the variadic parameter: `f(a, ..s)` is valid, `f(a, x, ..s)` is not; a spread in any other call (including builtins, variant constructors and `panic`/`assert` messages) is an error; its operand must be a slice (E0481 at the `..`).
- [fn.variadic.any] **`..any`:** for a variadic parameter of type `..any`, each listed argument of type `T ≠ any` is first copied into its own caller temporary (a boxed local of the caller, one per argument position per call site) and passed as an `any` referencing that copy with type id `type_id(T)` (§7.1.4). Untyped literals take their default type (`int`, `f64`, `rune`). An argument already of type `any` is passed unchanged. A `type` value cannot be passed (E0485).
- [fn.variadic.infer] Inference: for `xs: ..$T`, `T` is bound by the first listed argument (or the element type of a spread); the remaining listed arguments must then have type `T`. With no listed arguments and no spread, `T` cannot be inferred (E0806).

### 9.8 Pure functions

- [fn.pure.inferred] Purity is **inferred**, never declared. It is a property of the whole program, determined after all bodies (and generic instantiations) are checked, and is needed only to check contracts and asserts.
- [fn.pure.local] A function (or generic instantiation) is **locally impure** if any of these holds; otherwise it is *locally pure*:
  1. it is an `unsafe fn`, or its body contains an `unsafe` block (which also covers every `#foreign` call) or a `parallel` statement;
  2. its body writes to a place (assignment, compound assignment) that is not **local-rooted**: a place is local-rooted if it is a local variable of the function, or a field selection or array-index of a local-rooted array or struct place — reaching it involves no dereference (no `.*`, no auto-deref of a pointer, no slice or string indexing);
  3. its body calls a function value (a call whose callee is not a constant naming a function or builtin), or calls the builtin `panic`.
- [fn.pure.instr] Calls of the instrumentation primitives `prof.now` and `prof.record` (§23.9) do not make a function impure, so neither do the zones and counters of `std/prof`.
- [fn.pure.transitive] A function is **impure** if it is locally impure or calls, directly or transitively, a function that is locally impure; otherwise it is **pure**. Purity is the greatest fixed point: mutually recursive functions are pure unless one of them is locally impure. Builtins other than `panic` are pure. A call inside a compile-time evaluation in the body (§13.1: a `#run` operand, a local constant's initialiser, a macro invocation or its arguments) is not a call of the function and does not make it impure (rule 3 of `fn.pure.local` does not count it either).
- [fn.pure.meaning] A pure function cannot perform I/O or allocate (both need a capability), and cannot modify memory its caller can observe — it may only read through references and write its own locals.
- A contract or assert that calls an impure function is an error (E0602); implementations should name the first reason found on the chain (e.g. "`valid` is impure: `check` writes through parameter `s` at stack.w:12:5").

### 9.9 Function display names

[fn.name.display] Every function has a **display name**, used in trap reports, leak reports and profiles:

- a function that is the value of a module-scope constant: the canonical module path (`main` for the root module), `.`, the constant's name (`std/str.free`, `main.main`);
- an instantiation of a generic function: the generic's display name followed by the compile-time arguments formatted as in `type.name.canonical` (`std/pool.get(main.Tree)`);
- a function that is the value of a block-scope constant: the enclosing function's display name, `.`, the constant's name (`main.main.helper`);
- any other function literal: the display name of the innermost enclosing function — or, if it is not inside a function, the canonical module path, `.`, and the name of the enclosing module-scope constant — followed by `.fn@LINE:COL`, the position of its `fn` keyword (`main.main.fn@17:10`);
- a test: `test "NAME"` with the test's name as written (escapes decoded).

## 10. Errors

### 10.1 Model

[err.model.value] Errors are explicit values of type `Error` (32 bits; `ok` = 0). By convention a fallible function returns `Error` as its **last** result. There is no implicit propagation, no `try`, no exceptions, no unwinding.

### 10.2 Declaring errors

```
pub NotFound :: error "file not found"
```

- [err.decl.where] `error STRING` is permitted only as the entire initialiser of a module-scope constant declaration without a type annotation (E0325 at `error`). Each such declaration defines one distinct error. Its value is a nonzero id.
- [err.decl.message] The message must not be empty (E0326 at the STRING).
- [err.decl.alias] An alias `pub NotFound :: core.NotFound` is the same error (same id).
- [err.id.order] **Id assignment:** the error declarations of the program's modules (`mod.program`) are sorted by canonical name (`modulepath.Name`, byte-wise) and numbered from 1. Ids are therefore deterministic for a given program but not stable across programs. Compile-time code sees the same ids.
- [err.name.builtin] `error_name(e) -> string` returns the canonical name (`"std/core.NotFound"`; `"ok"` for `ok`). `error_message(e) -> string` returns the declared message (`"no error"` for `ok`).

### 10.3 Using errors

```
data, err := fs.read_all(sys.fs, sys.alloc, path)
if err != ok { return _, err }
switch err { case ok: … case core.NotFound: … else: … }

text := fs.read_all(sys.fs, sys.alloc, path) else err { return _, err }    // the same guard (§8.12)
text := fs.read_all(sys.fs, sys.alloc, path) else return                   // the same, with the detail (§8.12)
```

- §8.2 forbids silently dropping an `Error`.
- [err.use.other_results] When the error result is not `ok`, the other results are unspecified-but-valid values (usually zero or poison) and should not be used.
- Errors carry no payload. A function describes a failure with a detail result (§10.5). A function that finds several errors takes an `*errors.List(D)`, one that reports many diagnostics per call a `*diag.Sink` (§18.4).

### 10.4 Error-return traces

When an error reaches a handler far from where it began, the **trace** says how it got there: which `return` created it, and which `return`s passed it up. It is a debugging aid that the program can read (`errors.trace`, `errors.write_trace`, `log.trace`). What `errors.write_trace` writes for a missing file, newest first (the arrows are not part of it):

```
    main.load          main.w:6:5  std/core.NotFound   <- propagate
    std/fs.read_all    std/fs/fs.w:121:20
    std/fs.open        std/fs/fs.w:49:5
    std/core.Fs.open   std/core/core.w:123:9  (origin) <- the runtime failed
```

- [err.trace.stack] Each **thread of execution** has a **trace stack** of **records**, empty when it starts, with no held record. The threads of execution are `main`, each test, each task (§15.4), each thread (§15.5), each iteration of a parallel loop, each statement of a parallel block (§15), and each compile-time evaluation (§13.1). A record has a site, a code other than `ok` and a kind: `origin`, `during`, `propagate` or `spawn`. The stack and the held record change only as this section says.
- [err.trace.off] With `--error-trace=off` nothing is pushed or held in the threads of execution of the program's run time, and every trace read there is empty. Compile-time evaluations follow this section in both modes. A function value computed by a compile-time evaluation and called at run time behaves as that function does at run time. `build_option("error_trace")` is `"on"` or `"off"`, the run-time mode, also within a compile-time evaluation.
- [err.trace.of] The **trace** of a record is the record followed, unless its kind is `origin`, by the trace of the record directly below it. A trace that reaches a lost record or the bottom of the stack ends there and is **incomplete**; `err.trace.task` has one more case.
- [err.trace.capacity] After a push, only the 32 records nearest the top are present. The records below them are **lost**, and removing records later does not bring them back.
- [err.trace.source] Two evaluations are **in the same thread** if one thread of execution (`err.trace.stack`) performs both. An evaluation within a compile-time evaluation nested in a function (§13.1: `#run`, a local constant's initialiser, an array length in a local type, a `$` argument, and the others that section lists), within a statement of a parallel block, or within an iteration of a parallel loop is not in the same thread as an evaluation of the function outside it.

  A **trace-relevant event** of a thread is:
  - the evaluation by that thread of a call expression, after macro expansion, other than a call of a builtin (Appendix A) other than `panic`, a union variant constructor or a type function, a call of `prof.now` or `prof.record`, and any call evaluated within a contract condition (`err.trace.cond`); the calls in a `defer` body count where the body runs;
  - the execution by that thread of a `return` whose error operand is not a comptime-known `ok` (decided by value); the defers it runs come after it.

  What a block or an expression **contains** is what the thread that runs it evaluates when it runs: the statements of a block and the bodies of the `defer` statements in it, or the operands of an expression; never the bodies of nested function literals, of compile-time evaluations (`#run`) or of parallel statements. A block is **event-free** if it contains no call or `return` that is a trace-relevant event of the thread that runs it.

  Paths are those of the function's control-flow graph after `stmt.if.static` has removed the unselected branches; every other condition may take either value. Each exit edge of a block has its own copy of each `defer` body that runs on that edge, at the point where it runs, and each copy is considered on the paths that reach it. This rule, and `err.trace.handler` and `err.trace.push`, apply per generic instantiation. "Anywhere in the function" below means in the function after `stmt.if.static`. An **error source**, and its record, is one of:
  1. the error result of a call of an error function, other than a builtin, evaluated in the same thread as the `return` or error test that uses it; its record is the record on top when the call returns;
  2. a **direct read**: a read of a block-scope variable `v` of type `Error` that is not the operand of `&` anywhere in the function, such that on every path that reaches the read, the last assignment to `v` (by a define, a variable declaration or an assignment) stores the error result of a call as in 1 in the same thread as the read, and between that call's return and the read that thread performs no trace-relevant event and enters no guarded block (`err.trace.handler`) whose error test is a test of `v`, other than an event-free one; its record is that of the call.
  3. within the block of a handler H of the same function, not inside a nested function literal, a read of H's **handled error** (the first name bound by H's `else`, or the variable that is H's source), if no path from the entry of H's block to the read assigns it, and it is not the operand of `&` anywhere in the function. Its record is the record H holds.
- [err.trace.handler] After removing parentheses, an **error test** of an expression `s` of type `Error` is one of: `s != K` or `K != s`, with `K` a comptime-known `Error` equal to `ok`; `s == K` or `K == s`, with `K` a comptime-known `Error` not equal to `ok`; `A && B` where A or B is an error test of `s`; `A || B` where both are. (`!` is not recognised.) An `if` chain here is what remains after `stmt.if.static`: its comptime-known conditions are removed, and the block of one that selects its branch ends the chain as its final `else`. A **guarded block** is the block after a condition of an `if` or `else if` that is an error test; the final `else` block of an `if` chain whose first condition is `s == K` or `K == s` with `K` equal to `ok`; and a clause body of a `switch` on an operand `s` of type `Error` if no value the clause lists equals `ok`, or, for an `else` clause, if some clause lists a value equal to `ok`. A **handler** is:
  1. the block of an `else` clause on a call of an error function (`stmt.else.error`, `stmt.else.return`); its source is the call;
  2. a guarded block of an `if` chain whose `s` is an error source of the first or second form, if no condition of the chain up to the block contains a trace-relevant call other than `s`; its source is `s` (at most one expression satisfies this for a block);
  3. a guarded clause body of a `switch` whose operand is such a source `s`.

  When a handler's block is entered, the handler **holds** the record of its source until control has left the block, after the defers of the block have run, unless a `return` ends the hold earlier (`err.trace.push`). The **held record** is the record of the most recently begun hold (by a handler, or by a `return` under `err.trace.push`) that is still in effect.
- [err.trace.push] Executing a `return` whose error operand is not `ok` pushes one record, as soon as that operand's value is known, except where `err.trace.task` says otherwise. Its site is the location of the `return` keyword (for `S else return`, of that `return`; in spliced code, as `macro.loc.rule` says) and its code is that value.
  - If the error operand is an error source, the records above the source's record are first removed, and the kind is `propagate`.
  - Otherwise the records above the held record are first removed (all records, if none is held), and the kind is `during` if a record is held and `origin` if not.

  The holds of the handlers that the `return` leaves end, and the `return` holds the pushed record until its invocation returns. Then the records above it are removed and its hold ends. So every call that returns a non-`ok` error returns with exactly one record for that error on top.
- [err.trace.read] `errors.trace(buf)` returns the trace of the held record, newest first, truncated to `len(buf)` entries, and whether it is incomplete or was truncated. With no held record it returns no entries and `false`; with a held record that is lost, no entries and `true`. Each entry gives the kind, the code, the site's location (`diag.Loc`; empty for `spawn`) and the display name (§9.9) of the function instance that contains the site (for `spawn`, the child's entry function; for `err.trace.runtime`, the capability member).
- [err.trace.runtime] In the modules of the runtime (`std.src.runtime`: `std/rt` and `std/rt/report`), no read is an error source, no block is a handler, and a `return` pushes only as this rule says; code outside them that they call follows this section as usual. A function of these modules with an `Error` result that is `pub` or whose value is taken must carry `#tag rt.implements(M)`, where `M` names a capability member (§18.2) of the same type (E0427 at the declaration). A `return` of a non-`ok` error in such a function pushes, holds and removes records as `err.trace.push` says for a `return` whose error operand is not an error source; the site of its record is the declaration of the member `M`. Other `return`s in these modules push nothing. (`#foreign` functions cannot return `Error`, `ffi.ctype.def`.)
- [err.trace.task] [later] When `task.wait`, `task.run` or `thread.wait` returns the error of a child (the first child, in the order children end, whose error is not `Canceled`, or else the first whose error is `Canceled`), the records above the held record are removed. Then a trace and two records are pushed in order, instead of the record `err.trace.push` would push for that `return`, and the function pushes nothing else:
  - the trace that the child's entry function's record had when the child ended, oldest first, with its kinds; if that trace was incomplete, the new trace ends at its oldest record and is incomplete;
  - a `spawn` record naming the child's entry function;
  - a `propagate` record whose site is the `return` that returns the child's error.
- [err.trace.cond] A **contract condition** is a `requires`, `ensures` or `old` expression, or an argument of `assert` or `audit`. Evaluating one changes neither the trace stack nor the held record, including in the functions it calls.
- [err.trace.effect] The trace stack and the held record are read only by `errors.trace`, `errors.write_trace` and `log.trace`, which are impure. Pushing, holding and removing are not writes for `fn.pure.local`, and not observable effects (§7.12); they change no value the program computes. What these functions return is observable behaviour.
- [err.detail.trace] For traces, the operand considered in a `return` with a detail operand is the error operand.

*Note:* what this gives you:
- An error passed up with `else return`, `return f()`, or `if err != ok { return _, err }` right after its call keeps its whole path.
- A handler that returns its own error continues the trace. A handler that returns anything else records a `during` entry, printed "while handling", with the handled error's trace under it. Wrap the detail with `errors.Cause` to keep the old detail too.
- A handled error never appears in a later trace.
- An error that reaches a `return` through a variable after another call, after an earlier test of it whose block does work (calls, or returns an error), from storage, through `&`, or from `#run`, starts a new trace there. Its code and detail survive, its earlier path does not. Test everything about an error in one place (`switch`, or tests inside `if err != ok`).

### 10.5 Error details

```
open :: fn(f: *Fs, path: string, mode: OpenMode) -> (File, Error(Detail))

file, err := fs.open(sys.fs, p, .read)           // the detail is not received
file, err, info := fs.open(sys.fs, p, .read)     // info: fs.Detail, zero unless err != ok

return _, NotFound, Detail.{ op = .open, path = path, os = 2 }
```

*Note:* a detail is an optional, typed extra result that describes a failure. It is not a payload of `Error`: an `Error` value is still 32 bits (`type.error.repr`). The caller decides whether to receive it, by binding N or N + 1 values, and it exists only for a failure: it is evaluated only when the error operand is not `ok`, and it is the zero value otherwise.

- [err.detail.form] The last result of a function type or function literal may be written `Error(D)`, where `D` is a type expression. The result has type `Error`, and `D` is the function's **detail type**. A function whose last result is written `Error` has detail type `NoDetail` (`std/core.NoDetail`, an empty struct, aliased in the universe). Every function whose last result has type `Error` is an **error function** and has exactly one detail type.
- [err.detail.where] `Error(…)` is permitted only as the entire type expression of the last result of a function type or function literal, with exactly one argument (E0425 at `Error`). Here `Error` is any expression denoting the predeclared type `Error`. A variable, field, element, parameter or non-last result written `Error(D)` is therefore an error. `Error(D)` is not a value of type `type`.
- [err.detail.type] `D` must be a zeroable type (§5.21) (E0426 at `D`). In a generic function the condition is checked per instantiation.
- [err.detail.identity] The detail type is part of the function type (`type.fn.identity`). `fn() -> Error` and `fn() -> Error(NoDetail)` are the same type. There is no conversion between function types that differ only in their detail types (E0450).
- [err.detail.bind] A call to an error function with N results may be the entire right side of `:=` or `=` with N + 1 left elements. The (N+1)-th left element then receives the call's **detail result**, of type `D`, and is stored like any other result (`stmt.assign.order`). With N left elements, or in any other context, the detail is not received. The detail result of a call is received only in this form.
- [err.detail.return] In an error function with N results, a `return` statement may have N + 1 operands. The last is the **detail operand**, which is assignable to `D` (E0450). It is not `_` (E0613 at the `_`). The error operand (the N-th) is not the literal `ok` (E0617 at `ok`).
- [err.detail.eval] The operands of a `return` are evaluated left to right, except that the detail operand is evaluated after the error operand and only if the error operand's value is not `ok`. All of this happens before defers run (`stmt.defer.return_order`).
- [err.detail.value] The detail result of an invocation is the value of the detail operand if it was evaluated, otherwise the zero value of `D`. In particular, it is the zero value whenever the error result is `ok`, and on every `return` without a detail operand.
- [err.detail.forward] A `return` whose single operand is a call `f(…)` of an error function (`stmt.return.call_types`) is permitted when `f`'s result types equal the function's result types and the detail types are identical (the detail result is `f`'s), or when either detail type is `NoDetail` (the detail result is the zero value). Otherwise it is E0512 at the call. This applies to functions with one result too: `return check(x)` in a function returning `Error(D1)` is E0512 when `check` returns `Error(D2)`; `e := check(x); return e` drops the detail explicitly.
- [err.detail.unobservable] Whether a caller receives the detail result is not observable by the callee: an invocation's behaviour is the same in both cases. Producing a detail result is not a write to a place (`fn.pure.local`) and not an observable effect (§7.12).

*Note:* the idioms. A layer passes an error up unchanged with `else return` (§8.12), or propagates the code and wraps the detail: `else return .read` when its detail type is a union with a variant per failing step, or `return _, err, Config.{ path = p, cause = .read(rd) }`, so that `main` can still `switch err` across layers. A layer that maps an error to its own code keeps the original code and detail as an `errors.Cause(D)` field of its detail, which `errors.is`, `errors.find` and `errors.show` look through (§18.4, `std.errors.walk`). A module with a detail type exports `show :: fn(w: *io.Writer, err: Error, d: Detail) -> Error`, which writes a one-line description of its own level without a newline, and names it with `#tag errors.shown_by(Detail, show)` on the type, so that `errors.show` uses it (tutorial ch. 8, "Layers"). Detail types hold scalars, enums, static strings and strings the caller owns, such as a path argument, not slices of buffers the callee frees: a detail must not refer to memory that a defer of the callee frees. A detail is a fixed value, and so is the depth of its causes; several errors go in an `errors.List` over the caller's storage.

## 11. Modules

### 11.1 Modules and files

- [mod.dir.files] A **module** is a directory. All files whose names end in `.w` directly in that directory (not subdirectories) belong to it, processed in byte-wise sorted file-name order (order matters only for diagnostics). A module has one namespace shared by all its files.
- [mod.package] A **package** is a directory tree with a name: `std` (the standard library, shipped with the compiler) and the **project** (the directory given to the compiler). [later] Additional packages are given as `name=dir` roots by the build.
- [mod.root.dir] The **root module** is the project directory itself.
- [mod.root.file] If the compiler is given a single `.w` file instead of a directory, the root module consists of that file alone and the project directory is the directory containing it (other `.w` files there are not part of the root module, but subdirectories are importable modules as usual).
- [mod.root.main] The root module must declare `main` (§18.1) unless the command does not need an entry point (`w test`, `w check --lib`, §20.2) (E0002, E0003).
- [mod.program] The **program's modules** are the root module, the modules reachable from it through imports whose paths resolve (§11.2), and `std/core` with the modules reachable from it (`std/core` is always part of the program, `core.system.def`). Code that an implementation adds to run programs — its runtime, such as w1's `std/rt` on the compiled targets (§18.0) — is not part of the program even where it is written in W: it adds no errors to the numbering of `err.id.order` and no types to that of `generic.any.ids`, so the ids of a program are the same on every backend. Nor are the modules loaded only for the expression of `--lint-add` (`lint.add.scope`).

### 11.2 Imports

```
fs  :: import "std/fs"
lex :: import "front/lexer"
```

- [mod.import.decl] An import is an ordinary module-scope constant declaration whose value is a module. It is visible in every file of the importing module (module scope, §6.1).
- [mod.import.where] `import` must be the entire initialiser of a module-scope constant without a type annotation: a block-scope import is an error (E0316 at `import`), as is `import` anywhere else in an expression (E0317 at `import`), or an import with a type annotation (E0321 at the type).
- [mod.import.path] **Path syntax:** one or more segments separated by `/`, each segment matching `[a-z0-9_]+` (E0318 at the STRING). [mod.import.main] The path `main` is reserved: it is the canonical path of the root module (`mod.path.canonical`), which cannot be imported, so `import "main"` is an error (E0318 at the STRING) even if the project directory has a subdirectory `main` (paths below it, `main/x`, are ordinary).
- [mod.import.resolve] **Resolution:** if the first segment names a package (`std`, or a configured root), the rest of the path is relative to that package's directory; otherwise the whole path is relative to the project directory. A path that does not name a directory containing at least one `.w` file is an error (E0319 at the STRING). [mod.import.self] A module may not import itself (E0320 at the STRING).
- [mod.path.canonical] **Canonical module path:** `std/…` for the standard library; the project-relative path for project modules; `main` for the root module.
- [mod.import.cycles] Import cycles are permitted (declarations are order-independent across the whole program).

### 11.3 Module values

- [mod.value.select_only] A module value can only be used as the left operand of `.` (E0311); it cannot be stored, passed or compared. [mod.value.reexport] `pub m :: import "…"` re-exports the module as `thismodule.m`.

### 11.4 Visibility

- [mod.vis.internal] Every module-scope declaration is **internal** (visible only inside its module) unless prefixed with `pub`; selecting an internal declaration of another module is an error (E0313 at the selected name).
- [mod.vis.fields] **Struct fields** are internal unless marked `pub`, independently of the struct's own visibility. Outside the declaring module (the module containing the `struct` expression; for type-function results, the type function's module):
  - [mod.vis.field_access] reading, writing or addressing a non-`pub` field is an error (E0314 at the field name);
  - [mod.vis.field_literal] a non-empty composite literal of a struct with any non-`pub` field is an error (E0315);
  - [mod.vis.zero_copy] the zero value (`x : T`, `T.{}`) and copying are always permitted.
- [mod.vis.members] Enum members and union variants are as visible as the type.
- [mod.vis.signatures] Signatures of `pub` declarations may mention internal types; outside code then cannot name the type but can hold values of it.

## 12. Generics and compile-time parameters

### 12.1 Compile-time parameters

- [generic.param.explicit] `$T: type` is an explicit compile-time parameter, passed positionally like any argument: `list.List(int)`. `$N: int` (any permitted type) is an explicit compile-time value parameter.
- [generic.param.ct_type] The type of a `$` value parameter must be `type` or a type whose values can be materialised (§13.3) (E0813 at the type).
- [generic.param.type_plain] A parameter of type `type` need not be a `$` parameter: a non-`$` parameter of a compile-time-only type makes the function compile-time-only (`ct.only.fn`, §13.9) instead of generic.
- [generic.param.inferred] `x: P` where the type `P` contains `$T` (e.g. `x: $T`, `xs: []$T`, `l: *List($T)`) — `T` is an **inferred** compile-time parameter: it is not passed; it is bound by matching the argument's type against `P`. Each `$T` occurrence in a parameter type declares `T` once; later parameters and the result types refer to it as `T`.
- [generic.dollar.where] `$` may appear only in a parameter declaration (`$x: T`), inside the type of a parameter of a function literal in expression context, or inside the result type of a generic function (`generic.infer.expected`) (E0801 at the `$`).
- [generic.arg.comptime] Arguments for `$` parameters must be comptime-known (§13.2) (E0486), except as in `generic.arg.eval`.
- [generic.arg.eval] An argument for a `$` parameter that is not comptime-known, but refers to no **run-time local** (a variable, a run-time parameter, a result, or a binding that is not a constant), is evaluated at compile time; it is an evaluated position (`ct.trap.dep`). If its evaluation traps, that is an error (E0486 at the argument, with the trap), unless it is a dependent trap of an instantiation (`ct.trap.dep`).
- [generic.inst.cache] A function with any `$` parameter is **generic**. Each distinct tuple of compile-time arguments yields one **instantiation**, cached by (function, arguments). Type arguments are compared by identity; value arguments by value (strings by content).
- [generic.inst.depth] Since every instantiation's body is checked in full, a generic that instantiates itself with ever new compile-time arguments does not terminate; implementations bound the nesting of instantiations (`limit.inst.depth`) and report exceeding it (E0890).
- [generic.inst.cycle] An instantiation needed while evaluating its own signature is an error (E0812 at the call).
- [generic.not_value] A generic function is not a value: its name may only be called (E0807 at the name).
- [generic.decl.form] A generic function or type function must be the entire value of a constant declaration (E0808 at `fn`) without a declared type (E0809 at the name).

### 12.2 Inference by pattern matching

- [generic.infer.order] Parameters are processed left to right. For a parameter whose type pattern contains unbound `$` variables, the argument is typed without an expected type and its type is matched against the pattern:
  - `$T` matches any type and binds `T` (an untyped literal argument is first given its default type);
  - `*P`, `?P`, `[]P`, `[N]P` (where `N` may be `$N`) match the corresponding type constructor and recurse;
  - `F(P1, …, Pk)` where `F` is a type function matches a type created by the instantiation `F(A1, …, Ak)` (`generic.typefn.created`), recursing on each `Pi` against `Ai`;
  - anything else must be identical to the argument type.
- [generic.infer.pattern] A parameter type containing `$` in any other form (e.g. as an operand of an operator) cannot be matched (E0803 at the parameter type).
- [generic.infer.mismatch] An argument whose type does not match its pattern is an error (E0804 at the argument).
- [generic.infer.twice] A variable bound twice must bind identical types (E0805 at the argument that binds it the second time).
- [generic.infer.later] After a parameter's variables are bound, later parameters' types are known and supply expected types to their arguments.
- [generic.infer.expected] A `$T` in a result type declares an inferred variable too (`generic.param.inferred`), bound from the call's expected type (`expr.expected.positions`): `new_map :: fn(a: *Allocator) -> map.Map($K, $V, $ops)` called as `m: Counts = new_map(a)`. A result type containing `$` must be a pattern (`generic.infer.order`) (E0803 at the result type). After all arguments, if variables are still unbound and the call has an expected type, the expected type is matched against the result's pattern, which binds the unbound variables. The match binds all or nothing: if the expected type does not match, or it disagrees with a variable the arguments bound, nothing is bound by it. Variables bound by the arguments take precedence: the call's result is then checked against the expected type as usual (`expr.assignable`), so `x: u8 = id(3)` with `id :: fn(x: $T) -> $T` is E0450.
- [generic.infer.expected_results] A call whose results are stored in several positions has an expected type per result instead: the type of the left place of `p1, p2 = f()` and of an existing variable of `x, y := f()` (`stmt.define.reuse`; a new variable and `_` supply none), the same for the left side of a statement with an `else` clause (`stmt.else.error`: the `Error` result's position supplies none), and the function's result types for `return f()` (`stmt.return.call_types`). After all arguments, if variables are still unbound, the pattern of each result that still contains unbound variables is matched, in result order, against the expected type of its position, if it has one; all or nothing as above, over all the results together. So with `make :: fn(a: *Allocator, n: int) -> ([]$T, Error)`, `xs: []int` followed by `xs, err := make(a, 4)` binds `T = int`, and `return make(a, n)` in a function returning `([]u8, Error)` binds `T = u8`.
- [generic.infer.unbound] An unbound variable after all arguments and the expected type is an error (E0806 at the call).

### 12.3 Type functions

A function literal whose single result type is `type` and all of whose parameters are `$` parameters (it therefore runs only at compile time) is a **type function**. (With a non-`$` parameter it is a compile-time-only function, §13.9: not memoized, and it cannot use its parameters in type expressions, `ct.only.body`.)

```
pub List :: fn($T: type) -> type {
    return struct {
        items: []T
        count: int
    }
}
```

- [generic.typefn.result] A generic function with a result `type` has no other result (E0810 at the result list); with all its parameters `$` parameters it is a type function.
- [generic.typefn.memo] Type-function calls are memoized like instantiations (§5.20), so `List(int)` denotes one type. The created struct's fields are visible according to the type function's module.
- [generic.typefn.created] The result of an instantiation `F(A1, …, Ak)` is **created by** it if it is a nominal type (`struct`, `enum`, `union`, `distinct`) whose type expression was evaluated by the execution of that instantiation's own body (not by another type function it calls). Only such a result is named after the instantiation (`type.name.canonical`) and matched by a pattern `F(P1, …, Pk)` (`generic.infer.order`); any other result — a structural or predeclared type, or a nominal type created elsewhere (a module-scope type, or `C(T)` returned by `D :: fn($T: type) -> type { return C(T) }`) — keeps its own canonical name and is matched only as that type (`D(int)` is `main.C(i64)` and matches `C($T)`, not `D($T)`; `fn($T: type) -> type { return [2]T }` gives `[2]i64`).

### 12.4 Constraints are `requires` clauses

There are no traits, interfaces or concept declarations. Requirements on compile-time parameters are `requires` clauses that mention only compile-time parameters:

```
sum :: fn(xs: []$T) -> T
    requires type_info(T).integer != none || type_info(T).float != none
{ … }
```

- [generic.req.inst] Such clauses (the **compile-time clauses**) are evaluated once per instantiation, before its body is checked, and their value is cached. The order is: inference; the compile-time clauses; the result types that are not patterns. An instantiation whose clause is violated, or whose signature evaluation traps, is **invalid**: its body is not checked. A call of it is an error at the call (E0607 for a violated clause, E0901 for a trap), as `ct.trap.fail` says.
- [generic.body.per_inst] The statically reachable code of the body of a generic function is checked **per instantiation** (`generic.body.reach`), with the `$` names bound to the instantiation's arguments, in addition to the definition check (`generic.def.check`). Errors in the body are reported at their location in the generic's body (with the instantiation chain in human-readable output).
- [generic.body.reach] In an instantiation, statically unreachable code (`stmt.reach.static`) is not checked.
- Type predicates: `type_info` and its accessors, `is_zeroable`, `size_of`, `align_of`, `type_name` (§13.7), and functions over them such as `std/meta.is_c_compatible` (§18.4).

### 12.4.1 Dependent traps

A fold, query, evaluation or call that fails only for some compile-time arguments is not an error when the instantiation might not execute it: it becomes a run-time trap there. It is an error only when it must execute, and then it is reported at the call that leads to it.

```
name0 :: fn($t: type, deep: bool) -> string {
    if deep { return field_info(t, 0).name }    // name0(int): traps if deep
    return "?"
}
first_name :: fn($t: type) -> string { return field_info(t, 0).name }
main :: fn(sys: *System) -> int {
    return len(first_name(int))     // E0444 at field_info, "in main.first_name(i64), called at" here
}
```

- [ct.dep.param] An expression of an instantiation's code **depends on** a set of its compile-time parameters:
  - a compile-time parameter or inferred name depends on itself;
  - an expression depends on what its operands, its arguments and their types depend on;
  - a type expression depends on the parameters it names;
  - a local constant, variable or binding depends on what its declared type and its initialiser or operand depend on.

  A call **depends on the caller's compile-time parameters** if any of its compile-time or constant arguments does.
- [stmt.eval.own] The **own evaluation** of a statement excludes: nested blocks, branches, `switch` clause bodies, loop bodies, `else`-clause blocks and `defer` bodies; nested function literals and quotes; and the **excluded operands**: the right operand of `&&`/`||`, the message arguments of `assert`, and the detail operand of `return` (`err.detail.eval`). A `for` header, and the first evaluation of a `while` condition, belong to the loop's own evaluation. An excluded operand has its own evaluation.
- [ct.must.exec] A site in a body **must execute** if it is in the own evaluation of a statement that must execute. A statement must execute unless it is:
  - in a branch, clause or loop body whose selection or iteration is not comptime-known (every loop body counts as conditional);
  - in an `else`-clause block, a `defer` body, an `audit` statement, a nested function literal or a quote;
  - after a statement, in its block or an enclosing one, that terminates (`stmt.term.def`), or that contains `return`, `break`, `continue` or `else return` outside nested literals and quotes.

  A site inside an excluded operand does not must execute. A function's compile-time clauses and signature evaluations must execute at every call. Its run-time `requires` and `ensures` clauses must execute as its body's statements do (a `requires` on entry, an `ensures` at each return); its `audit` clauses do not.
- [ct.trap.dep] A **dependent trap** of an instantiation is one of the following, in an expression of its statically reachable code that depends on its compile-time parameters (`ct.dep.param`):
  - a fold (`ct.known.fold`) or a type-builtin query (§13.7) that traps;
  - an evaluation in an **evaluated position** that traps. An evaluated position is any compile-time evaluation of `ct.where.positions`, plus the arguments of `generic.arg.eval` and signature evaluations. Only a trap counts: step and heap limits, `#foreign`, materialisation and cycles (E0902–E0907) stay errors everywhere;
  - a call of a failing instantiation (`ct.trap.fail`), or a call with a violated constant-argument clause (`fn.requires.const_args`).

  A dependent trap is never reported at its own site. It is lowered as follows:
  - **A fold of a run-time check** (arithmetic, shifts, bounds, conversions, `unwrap`, `cast`) is left unfolded, and traps as a run-time operation with constant operands. An expression containing it is not comptime-known. If a comptime-required position, or static selection (an `if` or `switch` operand, the left operand of `&&`/`||`), would need its value — that is, the expression would be comptime-known but for the fold — the statement is a trap statement; for static selection, the branches, clauses and right operand are statically unreachable.
  - **A call of a doomed instantiation, or a call with a violated constant-argument clause,** is lowered normally: the trap happens in the callee.
  - **Everything else is a trap statement** (`ct.trap.stmt`): a query, an evaluation in an evaluated position, or a call of an invalid instantiation. The trap statement is the statement whose own evaluation contains it, or the excluded operand that contains it. A macro invocation whose argument traps is a trap statement at the invocation, and nothing is expanded.
- [ct.trap.fail] An instantiation is **failing** if it is invalid (`generic.req.inst`), or **doomed**: a dependent trap must execute in it (`ct.must.exec`). Doomed is the least fixed point over instantiations, decided after all bodies are checked.

  The rule applies at a **boundary call**: a statically reachable call of a failing instantiation that does not depend on the caller's compile-time parameters, in a non-generic body or an instantiation. At a boundary call:
  - **In an evaluated position,** the call is evaluated, and the error is what the evaluation reports: E0607 at the call for a violated clause, or E0901. This report stands for the instantiation's: an evaluation that reports an error and contains the call suppresses the witness report, even when it traps before it reaches the call. An evaluation that does not reach the call reports nothing of the call's own.
  - **Otherwise, for an invalid instantiation,** the error is E0607 at the first token of the call, at each such call (`diag.report.per_unit` then shows the first in each body). A trapping signature evaluation gives E0901 at the call. When the call is in the signature or a compile-time clause of an instantiation, that instantiation is invalid in turn, whichever call created it: its calls are reported or trap as this rule says for them, and the inner call reports nothing of its own.
  - **Otherwise, for a doomed instantiation,** the error is the **root witness's** error (E0441–E0444, E0607, E0608 or E0901) at the root witness's site, with the chain of calls from the reporting call (`in <instantiation>, called at <location>` lines). It is reported once per root witness, in a report of its own; the reporting call is the first boundary call by (display path, position).

  The **witness** of a doomed instantiation is its must-execute dependent trap chosen in this order: (1) the first, by the order key, that is not a call of a failing instantiation; (2) if there is none, the first call of an instantiation that failed at an earlier step of the fixed point, and the chain continues to that instantiation's witness. The order key is: statement ordinal, then compile-time operands first, then token offset. A violated constant-argument clause is its own witness (E0608 at that call); so is a call of an invalid instantiation (E0607 at that call). The **root witness** is where the chain ends. It is deterministic, but it is not necessarily the trap that would execute first.
- [ct.trap.stmt] A **trap statement** executes its statement in source order (`expr.order.ltr`, `expr.order.checks`, `stmt.assign.order`) up to the point where the trapping operation would be performed: every operand evaluation, load and implicit check that source order performs before that point, and nothing else. It then traps, with a report fixed at check time (§17.2: `trap.report.query`, `trap.report.clause`, `trap.report.eval`).
  - For a call of an invalid instantiation, or for a query, that point is the call's entry: the callee and the arguments are evaluated first, in order.
  - Compile-time operands (type positions, constant initialisers, `#run` operands, the arguments of `generic.arg.eval`, signature evaluations) precede every run-time operand of their statement, or of their excluded operand.
  - A trap statement terminates (`stmt.term.def`); the statements after it are statically unreachable.
  - A trapping excluded operand traps in place of its own evaluation, only when it is evaluated, and does not make its statement terminate.

  ```
  order :: fn($t: type, a: []int, i: int, deep: bool) -> int {
      if deep { return log("about to read") + a[i] + field_info(t, 0).offset }
      return 0        // order(int, a, 5, true): prints, then the bounds trap of a[i]
  }
  ```

### 12.4.2 The definition check

A generic's body is checked once on its own, with its compile-time parameters unknown, in addition to each instantiation's reachable code. An error that no binding of the parameters can avoid is reported even if nothing instantiates the generic, or no instantiation reaches the code.

```
first :: fn(xs: []$T) -> T {
    n: int = "one"          // E0450, with or without a call of first
    return xs[0] + 1.5      // pending on T: checked per instantiation only
}
```

- [generic.def.check] The signature and body of every generic function and type function are checked once, independently of their instantiations. This is the **definition check**. It runs before the first instantiation body of its generic is checked, and an instantiation proceeds if the check is in progress. Its errors have no instantiation chain. A generic with an error in its definition check is **erroneous**: the bodies of its instantiations are not checked, and its later calls make no instantiation and report nothing further.
- [generic.def.pending] In the definition check, an expression is **pending on** the compile-time parameters it depends on (`ct.dep.param`, with every compile-time parameter and inferred name unknown). A pending expression is never evaluated, and neither is the code of the definition check itself: a value that holds one of its functions (a local function or function literal, also inside a struct, optional or union) is pending. A type expression pending on a non-empty set is an **unknown type**:
  - it has no structure, and no type is created for it;
  - it matches every pattern, and binds the pattern's names to unknown types;
  - no rule reports an error about it or about its values;
  - an operation whose comptime-knownness depends on an unknown type (`len`, selection, indexing of a value of it) is pending.

  The binding of an `if v := e` or of a `switch` clause whose operand is pending is a pending constant (`stmt.if.static`, `stmt.switch.static`). A pending case value counts as one member of its type not named by the other cases, for `stmt.switch.exhaustive`. An invocation or `#insert` that is pending is not expanded; the locals its operands name are read (`stmt.error.unread_var`).
- [generic.def.rtdep] An expression has **run-time dependence** if it is not comptime-known (`ct.known.def`) for any binding of the compile-time parameters and pending local constants. A subexpression that is comptime-known, or known from a type for every binding (`type_of`, `len` of an array), is not such a dependence. In the definition check, an expression with run-time dependence where a comptime-known value or a type is required is E0486.
- [generic.def.select] In the definition check, an `if` condition or a `switch` operand that is pending and has no run-time dependence is a **pending selection**: some binding may select each of its branches. The checks that depend on the branch taken assume the most favourable one:
  - termination (`stmt.term.def`): the `if` or `switch` terminates if one of its branches, or clauses, does, and a block whose statement terminates in that sense terminates; so `stmt.term.missing` (E0513) and `stmt.else.leaves` (E0527) are not reported for an end that is reachable only through a pending selection;
  - a `break` under a pending selection inside its loop does not make the loop one that can complete (`stmt.term.def`);
  - a trapping fold or evaluation, or a violated clause, under a pending selection is not reported, as in statically unreachable code (`stmt.reach.static`).

  Instantiations are unaffected: they check the selected branch only.

### 12.5 Runtime polymorphism: capability structs and `any`

Runtime polymorphism uses plain structs of function values plus a type-erased data reference:

```
pub Writer :: struct {
    pub data:      any
    pub write:     fn(data: any, b: []u8) -> Error
    pub write_str: fn(data: any, s: string) -> Error
}
```

- [generic.any.to] `to_any(p: *T) -> any` stores the checked reference and `type_id(T)`.
- [generic.any.from] `from_any(T, a)` returns the reference as `*T` if `a`'s type id is `type_id(T)`, and traps (`any type`) otherwise. `any_is(a, T) -> bool` tests without trapping; `any_id(a) -> u32` and `any_type_name(a) -> string` expose the dynamic type (its canonical name, `type.name.canonical`).
- [generic.any.ids] Type ids are `u32`, nonzero, assigned after checking by sorting all types that reach `type_id`/`to_any`/`..any`/type switches/`from_any`/`any_is` in the code of the program's modules (`mod.program`; including the instantiations of generics that code uses, and the definition checks of its generics, `generic.def.check`, where an unknown type gets no id) by canonical name (byte-wise) and numbering from 1; deterministic for a given program. (A type named only in `from_any(T, a)` or `any_is(a, T)` still gets an id, so such a use can shift the ids of other types.)
- [generic.any.host] The `data` of capabilities constructed by the runtime (the `System` given to `main` and to tests) has an implementation-defined dynamic type; its `any_id` and `any_type_name` are implementation-defined and not observable behaviour.
- Capability values contain pointers, so they cannot be compile-time values (§6.2). Code that must be specialised can be written generic over the concrete implementation type (`b: *$B`) and call that implementation's functions directly.

### 12.6 Local generics

- [generic.local.scope] A generic function or type function declared at block scope sees the universe, the module scope of its module, and its own parameters, `$` names and locals — nothing else. A reference from inside it (signature or body) to any name declared in an enclosing block or function scope — a local constant, variable, parameter, `$` name or loop label of the enclosing function, including its own name — is an error (E0811 at the identifier), even if a module-scope declaration of the same name exists.
- *Note:* a local generic therefore cannot call itself by name; declare recursive generics at module scope.

## 13. Compile-time execution

### 13.1 What runs at compile time

- [ct.where.positions] The following are evaluated at compile time:
  - initialisers of all constants (`X :: e`, `X : T : e`), at module or block scope;
  - every expression in a type position (declared types, parameter/result/field types, array lengths, `cast`/`size_of`/… type arguments) and every argument for a `$` parameter;
  - `#run e`, anywhere an expression is allowed: `e` is evaluated at compile time and the result replaces the expression;
  - `requires` clauses on compile-time parameters (§12.4) and constant-argument clauses (§9.5);
  - type-function calls;
  - macro invocations and `#insert` operands (§24.4), tag values (§6.6) and lint runs (§24.8);
  - every other comptime-known expression (`ct.known.fold`).
- [ct.where.any_fn] Any function may be called at compile time, including recursive and generic ones, with the full language (loops, slices, allocation through an allocator passed to it, `unsafe` code).
- [ct.checked] Compile-time code is **always fully checked**: every trap condition of §17 is detected, `#unchecked` is ignored, `audit`s are enabled, and `unsafe` raw accesses are checked against the evaluator's allocations (a violation is a trap).
- [ct.trap.error] A trap during the execution of a function called at compile time is a compile error (E0901 at the first token of the expression being evaluated at compile time — for `#run`, its operand); the human-readable report includes the trap report and the compile-time call stack.
- [ct.foreign] Calling a `#foreign` function at compile time is an error (E0904 at the call).
- [ct.type_id] Evaluating `type_id` at compile time is an error (E0905 at the call); type ids are assigned after checking (`generic.any.ids`).
- [ct.cycle] A compile-time evaluation that needs a function whose checking depends on the result of that evaluation is an error (E0907 at the first token of the expression being evaluated, located like E0901: for `#run`, its operand).
- [ct.cycle.report] Such a cycle runs through function bodies and declarations: the evaluation calls a function whose body is being checked (`f`'s body evaluates `#run g()` and `g` calls `f`), or checking the needed function needs a constant whose initialiser is (or depends on) the evaluation (`N :: f()` where `f`'s body uses `N`; also `A :: B + 1`, `B :: 2 * f()` with `f` using `A`). It is reported once, as E0907 and not as E0309 (`decl.order.cycle`), at the expression of the first compile-time evaluation on the cycle in (display path, position) order (an initialiser that is only folded, like `A`'s, is not an evaluation), in the unit containing that expression; no other unit of the cycle reports an error for it. A unit outside the cycle whose evaluation needs a function on it may be left unchecked (`diag.report.cascade`); so, with `M :: f()` and `N :: f()` and `f` using both, one of the two is reported.

### 13.2 Comptime-known

- [ct.known.def] An expression is **comptime-known** if it is:
  - a literal, `true`, `false`, `none`, `ok`, a constant (including function, error and type constants), a `$` parameter, an enum member `E.m` or implicit selector with an expected enum type, a type expression, or `#run e`;
  - a builtin type query with comptime-known arguments (`size_of`, `align_of`, `type_name`, `is_zeroable`, `type_of`, `type_info` and its accessors, §13.7; not `type_id`, §12.5), or `len` of an array, of a `*[N]T` or of a comptime-known string;
  - an operator, `cast`, `truncate`, `bitcast`, `min`, `max`, `abs`, `unwrap`, `error_name` or `error_message` applied to comptime-known operands;
  - an index `a[i]` of a comptime-known array or string with a comptime-known index, a field selection `a.f` of a comptime-known struct, or an inspection `u.v` of a comptime-known union (`type.union.inspect`);
  - a composite literal or variant constructor all of whose elements are comptime-known.
- [ct.known.fold] Every comptime-known expression is evaluated at compile time with runtime semantics, wherever it occurs — even in code that is never executed. If its evaluation traps, it is an error located where the runtime trap would be reported (§17.3): E0441 (overflow, division, shift), E0442 (bounds, string boundary), E0443 (cast), E0444 (any other trap, e.g. `unwrap(none)`); except in statically unreachable code (`stmt.reach.static`), and for dependent traps (`ct.trap.dep`).
- [ct.known.not_asserts] `assert`, `audit`, `panic` and contracts other than those of §9.5 are statements or checks, not comptime-known expressions: `assert(false)` and `panic("unreachable")` are valid and trap only when executed.

### 13.3 Results that cross into the program

- [ct.materialise.ok] A compile-time value used at runtime is **materialised** into the program's read-only static data. Permitted: numbers, `bool`, `rune`, enums, `Error`, `string` and `bytes` (the bytes are placed in static data, §14.4), function values, and arrays/structs/optionals/unions of these.
- [ct.materialise.refs] Values containing `*T`, `[]T`, `any` or `rawptr` cannot be materialised (E0906 at the first token of the compile-time expression), and `type` values exist only at compile time (E0485).
- [ct.materialise.no_memory] Memory allocated during a compile-time evaluation is not reachable from the program.

### 13.4 The compile-time `System` [later]

- [ct.system.where] `#system` is an expression of type `*System`, permitted only lexically inside the operand of `#run` or inside an argument of a macro invocation for a parameter that is not of type `code` (`macro.call.args`) (E0910 at `#system`). It is the compiler's sandboxed System:
  - `fs` reads files inside the package roots only (writes fail with `PermissionDenied`); every file read is recorded (path and content hash) as an input of that evaluation;
  - `alloc` allocates in the evaluation's private heap;
  - `args` is empty; `env`, `clock`, `random`, `net`, `threads`, `ui`, `process` are present but every operation fails with `PermissionDenied` (unless the build program grants them).
- [ct.system.only] There is no other way for compile-time code to reach the outside world.

### 13.5 Determinism and caching

- [ct.once] The result of each `#run` occurrence (per instantiation of its enclosing generic function, and for its definition check), of each constant initialiser, of each type-function call and of each instantiation is as if it were evaluated exactly once per build.
- [ct.isolated] No evaluation can observe another, except through the values passed to it as arguments and the constants and types it refers to: memory allocated by one evaluation is not reachable from any other, and the result of an evaluation does not depend on which evaluations ran before it or in which order the checker schedules them. (Addresses are not observable at compile time, §14.11, so an implementation may reuse one heap.)
- [ct.deterministic] Together with §13.4 this makes every evaluation a deterministic function of its arguments, the code it runs, and its recorded inputs.
- [ct.limits] Each evaluation is subject to `limit.ct.steps` (E0902) and `limit.ct.heap` (E0903), located like E0901.
- [later] Results of `#run` are cached across builds keyed by a hash of (IR of all reachable code, arguments, recorded inputs).

### 13.6 Host and target

- [ct.target.view] Compile-time code observes the **target**: `size_of`, `align_of`, layouts and integer behaviour are those of the target (§14.11). [later] `build.target()` describes the target architecture and OS. [later] Compile-time FFI is available only in the native compiler (`design.md` §13).

### 13.7 Type introspection

- [ct.introspect.v0] `size_of(T)`, `align_of(T)`, `type_name(T) -> string` (the canonical name), `type_id(T) -> u32`, `is_zeroable(T) -> bool`, `type_of(e) -> type` (`e` is checked but not evaluated), and `type_info(T)` with its accessors (below).
- [ct.typeinfo] **Type information.** `type_info(T)` describes the type `T` in full, with these universe types:

  ```
  TypeInfo :: union {
      boolean; rune; string; error_value; any_value; raw_pointer; type_value; bytes_value; code_value
      integer:       IntInfo        // signed: bool, bits: int
      float:         int            // 32 or 64
      array:         ArrayInfo      // len: int, elem: type
      slice:         type           // element type
      pointer:       type           // target type
      optional:      type           // payload type
      record:        int            // number of fields
      enumeration:   EnumInfo       // backing: type, members: int
      tagged:        int            // number of variants
      function:      FnInfo         // params: int, results: int, detail: type, is_unsafe: bool, variadic: bool
      distinct_type: type           // base type
  }
  IntInfo     :: struct { signed: bool; bits: int }
  ArrayInfo   :: struct { len: int; elem: type }
  EnumInfo    :: struct { backing: type; members: int }
  FnInfo      :: struct { params: int; results: int; detail: type; is_unsafe: bool; variadic: bool }
  FieldInfo   :: struct { name: string; type: type; offset: int; is_pub: bool }
  MemberInfo  :: struct { name: string; pattern: u64 }
  VariantInfo :: struct { name: string; has_payload: bool; payload: type }
  ```

  (All fields of these types are visible everywhere; they are compile-time-only types, `ct.only.types`, except `IntInfo` and `MemberInfo`. `record` is a struct, `tagged` a union; `bytes_value` is the kind of `bytes`, §5.22, and `code_value` that of `code`, §24.1. `StaticId`, §13.11, is described as a `record`.)
  - [ct.typeinfo.def] `type_info(T) -> TypeInfo` gives the variant for T's kind. For a `distinct` type the result is `.distinct_type(base)`; for `int` and `uint` it is that of `i64` and `u64`. Aggregates are described by counts, and their parts are read with `field_info(T, i) -> FieldInfo` (structs, in declaration order), `member_info(T, i) -> MemberInfo` (enums, in declaration order; `pattern` is the member's value, zero- or sign-extended from the backing type to 64 bits), `variant_info(T, i) -> VariantInfo` (unions, in declaration order; `payload` is `NoDetail` when `has_payload` is false), `param_info(T, i) -> type` and `result_info(T, i) -> type` (function types; for a variadic last parameter `..E`, the slice type `[]E`; the results include a last `Error` result and exclude the detail, which is `FnInfo.detail`, `NoDetail` for a plain `Error` and for functions that are not error functions). Each accessor `requires 0 <= i && i < N` for the corresponding count N, and `requires` the kind it reads: with comptime-known arguments a violation is an error at the call (E0444, `ct.known.fold`), otherwise a trap (`requires`; E0901 when evaluated at compile time).
  - [ct.typeinfo.complete] These builtins need T's definition complete (and its layout, for `size_of`, `align_of`, `is_zeroable` and `field_info`). Needing them during the evaluation on which T's completion depends is an error (E0907, `ct.cycle`; for example `S :: struct { a: [type_info(S).record]int }`), reported at the query, also when the query is in an instantiation or type-function body that the evaluation needs, and whether or not the evaluation would reach it.
  - [ct.typeinfo.known] With comptime-known arguments the builtins are comptime-known (`ct.known.def`); outside compile-time-only functions their arguments must be comptime-known (E0486 at the argument). In compile-time-only functions (§13.9) they also accept arguments that are not comptime-known, such as a `type` parameter that is not a `$` parameter; the result is then computed when the function is evaluated.
  - [ct.typeinfo.runtime] Their results are compile-time-only values except for the integers, booleans and strings read from them and `MemberInfo`: `field_info(T, i).name` is a materialisable `string`, `type_info(T).record` an `int`.

### 13.8 `#insert`

*Note:* `#insert e` splices a `code` value (§24.4, `macro.insert.operand`). It takes no string; `ast.parse_expr` and `ast.parse_list` (§24.3) turn a string into code where that is really wanted.

### 13.9 Compile-time-only functions

*Note:* compile-time code needs to hold `type` and `code` values in variables, fields and parameters (to loop over the fields of a type, or to build syntax). A function that does so cannot run in the program; this section says which functions those are and where they may be used.

- [ct.only.types] The **compile-time-only types** are `type`, `code` (§24.1), `lint.View` (§24.8), and every struct, array, slice, pointer, optional or union type that has a field, element, target, payload or variant of a compile-time-only type (`TypeInfo`, `[]code`, `*lint.View`). A struct, array or union type may have fields, elements or variants of compile-time-only types (`type.type.no_runtime` does not apply to them); it is then compile-time-only itself. Function types are not compile-time-only. The size and alignment of a compile-time-only type are implementation-defined (its values exist only at compile time), and it is not zeroable.
- [ct.only.opt] `?T` for a compile-time-only `T` (including `?type`) is a compile-time-only type, permitted where compile-time-only values are permitted: in compile-time positions (§13.1) and in compile-time-only functions.
- [ct.only.fn] A function is **compile-time-only** if:
  - it is a type function;
  - any of its non-`$` parameters or its results has a compile-time-only type (its *signature* is compile-time-only);
  - it is a function of `std/ast` or `std/lint`;
  - or its body, outside compile-time positions (§13.1), calls a compile-time-only function or uses one as a function value.

  Compile-time-onlyness through calls is the least fixed point over the call graph; it is computed together with purity (§9.8), after all bodies are checked.
- [ct.only.body] In a function whose signature is compile-time-only, and in a type function, variables, parameters (including non-`$` parameters of type `type`), fields, elements and results of compile-time-only types are permitted (`type.type.no_runtime` does not apply to them). A `type` value that is not comptime-known may be compared, stored, passed, quoted (`code.quote.convert`) and given to the type builtins, but not used in a type position (E0486 at the expression, `type.expr.position`).
- [ct.only.runtime] A compile-time-only function cannot be needed at run time. It is an error (E0485 at the call or at the name) if `main`, a test body or an `#export` function [later] calls a compile-time-only function, or uses one as a function value, outside a compile-time position; so is any other use of a value of a compile-time-only type outside a compile-time position in a function that is neither a type function nor has a compile-time-only signature (`type.type.no_runtime`; such a function may still be compile-time-only through its calls, but its locals are checked while its body is, before the fixpoint is known). A materialised value (§13.3) that contains a compile-time-only function value is an error (E0906). In other functions a call of a compile-time-only function makes the caller compile-time-only (`ct.only.fn`); it is not an error by itself.
- [ct.only.lowered] Compile-time-only functions are evaluated only at compile time. They are not part of the program's executable code (an implementation lowers them only for compile-time execution).

### 13.10 Build options

- [ct.build.option] `build_option(name)` is comptime-known and has type `string`; `name` must be a comptime-known string naming one of the build options below (E0913 at the argument otherwise). Its value is that of the build being compiled:

  | Name | Values | Set by |
  |---|---|---|
  | `"instrument"` | `"off"`, `"zones"`, `"functions"` | `--instrument` (§23.4); `"off"` for `w check` |
  | `"audit"` | `"on"`, `"off"` | the build mode and `--audit` (§20.1) |
  | `"error_trace"` | `"on"`, `"off"` | `--error-trace` (`err.trace.off`) |
  | `"target"` | `"c"`, `"linux-aarch64"`, `"interp"` | `--target` for `w build` (§20.2); `"interp"` when the program is not built for a target (`w run`, `w test` and `w check` of an implementation that interprets) |

- [ct.build.target] A program may select code per target with `build_option("target")` and a comptime-known `if` (`stmt.if.static`), e.g. a capability implemented with `raw.syscall` on native Linux, with `#foreign` POSIX calls on the `c` target and portably elsewhere. Each version must have the same observable behaviour (`build.mode.same_behaviour`); only how it is achieved may differ. An implementation that runs `w run` by building and executing the program for a target (rather than interpreting) reports that target.

- [ct.build.input] [later] The value of a build option is an input of every evaluation that reads it (`ct.deterministic`): a result cached across builds (§13.5) is reused only for the same value.
- *Note:* build options exist so that library macros can generate different code per build, as `std/prof` does for instrumentation (§23.9). They are deliberately few: everything else that differs between builds (`release`, and the target, whose option selects implementations, not behaviour) must not change observable behaviour (`build.mode.same_behaviour`). Build programs (§20.2) may add options later.

### 13.11 Static registries

```
Zone :: struct {}                              // a registry: any nominal type
id := static_id(Zone, "parse")                 // StaticId of the key "parse" in Zone
name := static_key(id)                         // "parse"
for i in 0..static_count(Zone) { … static_at(Zone, i) … }
```

- [ct.registry.def] A **static registry** is identified by a nominal type `R` (§5.20; the idiom is an empty struct). The **keys** of `R` are the `key` arguments of the calls `static_id(R, key)` that occur in the program's checked code — every checked function body, the statically reachable code of every instantiation, the definition check of every generic outside pending expressions (`generic.def.pending`), and every expansion (§24.4), whether or not it is executed — without duplicates. `R` and `key` must be comptime-known (E0486), `key` a `string` (E0450).
- [ct.registry.order] The keys of `R` are ordered byte-wise. `static_count(R) -> int` is their number, and `static_at(R, i) -> StaticId` is the id of the key at index `i`; an `i` outside `0 .. static_count(R)` traps (`bounds`, located at the call, `trap.loc.rules`, as an index of the key table). `static_id(R, key) -> StaticId` is the id of `key`, and `static_key(id) -> string` its key (`""` for the zero `StaticId`). Ids of the same registry and key are equal (`==`); ids of different keys or registries are not.
- [ct.registry.opaque] `StaticId` is a predeclared zeroable type of 4 bytes (a struct of `std/core` with an internal field, aliased in the universe like `NoDetail`) whose only operations are `==`, `!=`, `static_key` and passing it to `prof.record` (§23.9); its representation is not observable. The ids are assigned after checking (like type ids, `generic.any.ids`).
- [ct.registry.ct] The results of these builtins are not comptime-known. `static_id` and `static_key` may be evaluated at compile time; a `StaticId` obtained by a compile-time evaluation cannot be materialised (E0906), and within that evaluation `static_key` and `==` behave as `ct.registry.order` says. `static_count` and `static_at` depend on the whole program and evaluating them at compile time is an error (E0905 at the call).
- *Note:* a registry is whole-program data that no macro can compute: every module may add keys, and the table is complete only after checking. `std/prof` names its zones and counters through the registries `prof.Zone` and `prof.Counter`, and the runtime writes `static_key(id)` for the ids it recorded (§23.9).

## 14. Memory and safety

### 14.1 Principles

[mem.safe.no_ub] Safe code has **no undefined behaviour**. Every operation either has a defined result or traps. Memory safety rests on four rules:

1. Every reference (`*T`, `[]T`, `string`, `any`) carries a capability — the location of its allocation header and the generation it expects — and every access checks it.
2. Safe code cannot forge references: no integer↔pointer conversion, no pointer arithmetic, no reinterpretation of bytes as references, no untagged unions.
3. Memory with a header is never reused under the same generation (§14.8).
4. Safe code cannot observe uninitialised memory (§6.5) and cannot form interior pointers into memory whose type can change under it (union and optional payloads, §14.7).

### 14.2 Representation of references

[mem.ref.layout] All fields little-endian:

```
*T        (16 bytes)  { addr: u64 @0, gen: u32 @8, hoff: u32 @12 }
[]T       (24 bytes)  { addr: u64 @0, gen: u32 @8, hoff: u32 @12, len: u64 @16 }
string    (24 bytes)  same as []u8
any       (24 bytes)  { addr: u64 @0, gen: u32 @8, hoff: u32 @12, tid: u32 @16, pad: u32 @20 }
fn(…)     (8 bytes)   { code address }
rawptr    (8 bytes)   { address }
```

- [mem.ref.addr] `addr` is the address of the referenced object (for slices and strings, of element 0).
- [mem.ref.hoff] `hoff` is the distance in bytes from the allocation header to `addr`: **header address = addr − hoff**.
- [mem.ref.gen] `gen` is the generation the reference expects to find in the header.
- [mem.ref.empty] The zero/empty slice and string are all-zero; they are never dereferenced because every element access is bounds-checked first.
- [mem.ref.none] `none` for `?*T`, `?any`, `?fn` is `addr = 0`; for `?[]T`, `?string` it is `len = 0xFFFF_FFFF_FFFF_FFFF`. No live reference has `addr = 0`.

### 14.3 Allocation headers

```
Header (16 bytes, 8-aligned)  { gen: u32 @0, flags: u32 @4, size: u64 @8 }
```

- [mem.header.gen] `gen` is the current generation: `0` = static (never changes), `1 … 0xFFFF_FFFE` = live/free cycles, `0xFFFF_FFFF` = **retired** (never valid again).
- [mem.header.flags] `flags`: bit 0 `STATIC`, bit 1 `FRAME`, bit 2 `POISON`; bits 16–31 belong to the allocator; others reserved (zero).
- [mem.header.size] `size` is the number of bytes the header covers after itself. A header covers the region `[header + 16, header + 16 + size)`. All references under it point into that region.
- [mem.header.max] Because `hoff` is 32-bit, the region must lie within `2³² − 1` bytes of the header: **the maximum allocation size is 2³² − 17 bytes**; a larger request fails with `OutOfMemory`.

### 14.4 Static data

- [mem.static.header] All static data that safe code can reference (string literal bytes and materialised strings) lies in one read-only region covered by a single **static header** with `gen = 0`, `flags = STATIC`. References to it carry `gen = 0`.
- [mem.static.poison] The runtime also provides the **poison header** (`gen = 0`, `flags = STATIC|POISON`, `size` = 64, covering 64 zero bytes) used by poison pointers (§5.21), whose `gen` is `0xFFFF_FFFF` and so never matches.
- [mem.static.free] Freeing a reference whose header has `STATIC` traps (`bad free`).
- [mem.static.unaddressable] Materialised non-reference constants (numbers, arrays of numbers…) are not addressable and need no header.

### 14.5 Access checks

- [mem.check.deref] **Dereference of `p: *T`** (`p.*`, `p.f`, `p[i]` on `*[N]T` after its bounds check): if the `gen` field of the header at `p.addr − p.hoff` differs from `p.gen`, trap (`stale`, or `poison` if the header has `POISON`); then access `[p.addr, p.addr + size_of(T))`.
- [mem.check.ptr_nobounds] No bounds check is needed for `*T`: a `*T` is only ever created covering `size_of(T)` bytes inside its header's region, and a region's size never changes while its generation is unchanged.
- [mem.check.elem] **Element access `s[i]` of a slice or string:** if `(u64)i >= s.len`, trap (`bounds`; a signed `i < 0` also fails this unsigned compare); then if the header's `gen` differs from `s.gen`, trap (`stale`/`poison`); then access `s.addr + i * size_of(T)`.
- [mem.check.order] The bounds check precedes the generation check (so empty slices never touch memory).
- [mem.check.derive] **Deriving references** never accesses memory and performs no generation check:

| Expression | Result |
|---|---|
| `&p.f` (`p: *S`) | `{p.addr + off(f), p.gen, p.hoff + off(f)}` |
| `&s[i]` (bounds-checked) | `{s.addr + i*size(T), s.gen, s.hoff + i*size(T)}` |
| `s[lo..hi]` (bounds-checked) | `{s.addr + lo*size(T), s.gen, s.hoff + lo*size(T), hi − lo}` |
| `&local`, `&local.f`, `local[..]` | a frame reference, §14.6 |

- [mem.check.shared_gen] Derived references share the generation and header of their base, so freeing (or resetting) an allocation invalidates every pointer into its interior at once.
- [mem.check.string_eq] Comparing two strings with `==`/`!=` reads their bytes: when both lengths are equal and non-zero, both are generation-checked (left operand first) before the bytes are compared.

### 14.6 References to locals (boxed locals)

- [mem.box.def] A local variable is **boxed** if the function takes a reference into it anywhere: `&x`, `&x.f`, `&x[i]`, slicing an array local `x[..]`, or `for &e in x`. Other locals are ordinary and cannot be referenced.
- [mem.box.frame] Boxed locals live in the thread's **frame region**. Every function invocation that has boxed locals obtains a **frame header** on entry and bumps its generation on exit (every exit path), so every reference to its boxed locals becomes stale when the invocation ends. Dereferencing such a reference later traps (`stale`).
- [mem.box.storage] Within one invocation, each boxed local has its own storage for the whole invocation (never shared with another variable, even one in a disjoint scope). A reference taken to a block-scoped boxed local in one loop iteration therefore refers to the same, still-initialised, same-typed storage in the next iteration: this is well-defined.
- [mem.box.retire] A frame header whose generation reaches `0xFFFF_FFFF` is retired and replaced. [mem.box.flags] Frame headers have `flags = FRAME`; freeing a frame reference traps (`bad free`).
- [mem.box.exhausted] Exhausting the frame region traps (`frame region`); `limit.rt.frames` gives the minimum capacity. *Note:* a recommended layout is described in `design.md` §3.3.

### 14.7 No interior references into variant storage

[mem.variant.no_ref] It is impossible in safe code to form a reference to the payload of a union or of an optional: `switch` and `if v := …` bind copies, and `&` of a payload is not a place (E0478). To modify a payload, copy it out, modify the copy, and assign the whole union.

### 14.8 The allocator contract

Allocators are capabilities (§18.3) implemented with `unsafe` code. Every allocator **must** maintain these invariants; safe code's memory safety depends on them (violating them is undefined behaviour of the unsafe code, §14.9):

- [mem.alloc.i1] **I1 Header stability.** Once a 16-byte range has been used as a header, it remains a header (obeying I2) for the rest of the process and is never part of any payload.
- [mem.alloc.i2] **I2 Generation monotonicity.** A header's `gen` changes only by `+1` and never goes back. A header whose `gen` reaches `0xFFFF_FFFF` is retired: it is never handed out again. `raw.bump_gen` implements this.
- [mem.alloc.i3] **I3 No reuse under the same generation.** A payload byte handed out under header `h` at generation `g` is handed out again (under any header) only after `h.gen ≠ g`.
- [mem.alloc.i4] **I4 Headers stay mapped.** Header memory remains mapped and readable for the life of the process. Payload pages of freed memory may be released to the OS provided headers are unaffected.
- [mem.alloc.i5] **I5 Shape.** A block returned by `alloc(size, align)` satisfies: `header` is 8-aligned and holds a live `gen` (≠ 0, ≠ retired); `addr` is aligned to `align`; `[addr, addr + size)` lies inside the header's region; `addr + size − header ≤ 2³² − 1`; the memory is not referenced by any other live block (except arena chunks).
- [mem.alloc.free_size] **The size given to `free`.** `free(data, block)` gets the `addr` and `header` that `alloc` returned, but `block.size` may be smaller than the size `alloc` was asked for, down to 0: functions that return a prefix of their block (`str.finish`, `list.take`, `path.clean`, `io.read_all`) let their callers free it with the prefix's length. An allocator that needs the block's real size records it itself (`mem.tracking` keeps it in front of the block).
- [mem.alloc.arena] **Arenas** obtain chunks (each with one header) from a parent allocator and hand out interior blocks under the chunk's header. `free` of an object is a no-op; **reset** bumps each chunk header's `gen`, invalidating every pointer into the arena at once, and then reuses the chunks.
- [mem.free.checks] **`mem.free`** (the safe entry point) traps (`bad free`) if the reference is stale, or if its header has `STATIC` or `FRAME`; the allocator's `free` traps (`bad free`) if the block is not the start of an allocation it made.
- [core.alloc.resize] **Resizing.** `resize(data, block, new_size)` (where the allocator has it, `core.cap.optional`) either changes the block's size to `new_size` in place — same `addr` and `header`, the first `min(block.size, new_size)` bytes unchanged, I1–I5 holding for the block with its new size — and returns `true`, or does nothing and returns `false`. `block` must be live and have the `addr` and `header` `alloc` returned; its size is at most that of the last `alloc` or successful `resize` (it may be smaller, as for `free`, `mem.alloc.free_size`), and only its first `block.size` bytes are kept. An allocator that cannot tell the block's real size returns `false`. `mem.grow` uses it before falling back to allocate, copy and free, so a slice that grows in place keeps its address. The arena (`mem.arena_allocator`) resizes the block it handed out last, within its chunk; the runtime's allocator and `mem.tracking` provide no `resize`.
- [mem.alloc.nozero] An allocator's `alloc` need not zero memory: the safe `mem` functions always initialise what they hand out.

### 14.9 Unsafe code

- [mem.unsafe.context] An **unsafe context** is the body of an `unsafe { }` block or of an `unsafe fn` literal. Only in an unsafe context may code:
  - call an `unsafe fn` (including everything in `std/raw` and `str.view_bytes`) (E0701 elsewhere);
  - convert between `rawptr` and `uint` with `cast` (E0702 elsewhere);
  - [later] declare and access untagged unions, and perform pointer arithmetic on raw pointers beyond `std/raw`.
- [mem.unsafe.rawptr] Every operation on a `rawptr` other than storing, copying and `==`/`!=` (arithmetic, dereference `.*`, indexing) is an error in safe code (E0703); `std/raw` provides those operations as unsafe functions.
- [mem.unsafe.ub] Misuse in unsafe code — violating the allocator contract, storing a non-UTF-8 string, constructing a reference outside its header's region, data races — is **undefined behaviour**. Unsafe code must uphold every invariant safe code relies on (§5, §14.1–§14.8) at the boundary of the unsafe context. (At compile time such misuse is detected where possible and traps, `ct.checked`.)

### 14.10 `#unchecked` blocks [later]

[mem.unchecked.omit] Inside `#unchecked { … }` the **implicit** checks are omitted: index and slice bounds, generation checks, integer overflow and division checks, shift range, and string boundary checks. Violating one of them there is undefined behaviour. **Explicit** checks remain: `assert`, `audit`, contracts, `unwrap`, `cast`, `from_any`, `panic`. `#unchecked` has no effect at compile time (§13.1).

### 14.11 Targets and layout

- [mem.target.lp64] The targets are `linux-aarch64`, `linux-x86_64` [later], and **`c`** (portable C89 source, §14.13). Every target is 64-bit and little-endian, with **LP64** sizes and natural alignment: `i64`/`u64`/`f64`/`rawptr`/function values are 8 bytes, 8-aligned. The layouts of §5 and §14.2–§14.3 are therefore the C layouts of the corresponding C structs, and compile-time `size_of`/`align_of` match what the target C compiler computes.
- [mem.target.c_requirements] The `c` target requires a C implementation with 8-bit bytes, two's complement integers, 8-byte data pointers and 8-byte-aligned 64-bit integers, little-endian byte order, and IEEE 754 `float`/`double`. The generated program must detect a violated assumption — as a C compile error or a trap at startup — and never misbehave silently. [later] A 32-bit `c` ABI variant.
- [mem.target.ct_memory] The compile-time evaluator may use any internal memory model. Only target-visible properties are observable at compile time: sizes, alignments, offsets, integer behaviour. Addresses (`cast(uint, r)` on a `rawptr`) are unspecified at compile time.
- [mem.target.frame_pointers] **Frame pointers.** On native targets every function — compiled W code and the runtime — maintains a frame-pointer chain in every build mode (aarch64: `x29` points to the saved `{x29, x30}` pair; x86-64: `rbp` to the saved `{rbp, return address}` pair), so that backtraces (§17.2), the sampling profiler (§23.5) and external profilers can unwind the stack without unwind tables. The `c` target's output must not prevent this (*Note:* compile it with `-fno-omit-frame-pointer` where available).

- [mem.target.native_foreign] **`#foreign` on native targets.** An implementation's native targets need not support `#foreign` (they may produce executables without a C toolchain or C library): `w build --target=linux-aarch64` of a program that uses a `#foreign` function — calls it or takes its value, in code reachable from the entry point or the tests being built — may fail with a message on standard error (no diagnostic code) and exit status 1, writing no output file. `build.driver.run_foreign`'s requirement that `w build` builds such programs applies to the `c` target. The target and its runtime are described in `docs/native-aarch64.md`.

### 14.12 C interop

**Foreign functions.**

```
c   :: import "std/c"
fputs :: #foreign "fputs" unsafe fn(s: rawptr, f: rawptr) -> c.int
```

- [ffi.foreign.decl] `#foreign NAME T` is a constant expression whose value is the external C function `NAME` with W type `T`. [ffi.foreign.unsafe] `T` must be an `unsafe fn` type (E0704 at `T`). [ffi.foreign.ctypes] Its parameter and result types must be **C-compatible** (E0705 at the offending type) and it has at most one result (E0706 at the second result). [ffi.foreign.name] `NAME` is a non-empty (E0707) `"symbol"` or `"library:symbol"`; the library part is ignored by the `c` target and selects the shared object for a dynamic import on native targets [later].
- [ffi.foreign.abi] Calls use the platform C ABI. Because the type is `unsafe fn`, calls happen only in unsafe contexts. C variadic functions (`printf`) cannot be declared [later] (E0001, `conf.later.report`).
- [ffi.ctype.def] **C-compatible types:** integer and float types, `bool` (one byte holding 0 or 1, as C99 `_Bool` on the targets), `rawptr` (C `void *`), function values of `unsafe fn` types with C-compatible signatures (they must have been obtained from `#foreign` or `#export`), enums (their backing type), arrays of C-compatible types, and structs all of whose fields are C-compatible. Checked references, slices, strings, optionals, unions and `any` are not C-compatible. A C-compatible struct's layout is exactly the C layout of the same fields in the same order; `std/meta.is_c_compatible(T)` (§18.4) tests it.
- [ffi.std_c] `std/c` provides target-dependent aliases: `c.char` (`i8` or `u8`), `c.int` (`i32`), `c.uint` (`u32`), `c.long`/`c.ulong` (`i64`/`u64` on LP64), `c.longlong` (`i64`), `c.size_t` (`u64`), `c.double` (`f64`), `c.float` (`f32`), and helpers `c.cstring(a: *Allocator, s: string) -> ([]u8, Error)` (NUL-terminated copy) and `c.addr(b: []u8) -> rawptr` (unsafe; address of element 0).
- [ffi.memory.c] Memory obtained from C has no allocation header, so no checked reference to it can be made; access it with `raw.load`/`raw.store`/`raw.copy` on `rawptr`, or copy it into W-allocated memory.

**Exported functions [later].** [ffi.export.decl] `name :: #export "symbol" fn(…) -> …` gives the function an externally visible C-ABI entry point `symbol`; its signature must be C-compatible. Exported functions may be called only on threads initialised by the W runtime (they need a frame region); [later] a `w_thread_attach()` entry point for foreign threads. W functions passed to C as callbacks must be `#export`ed.

### 14.13 The `c` target

The `c` backend is a general-purpose backend: its output is portable **strict C89** source, used for bootstrapping, portable distribution and C interop. W memory is ordinary C memory.

- [ctarget.c89] The output is one C source file that a conforming C89 implementation meeting `mem.target.c_requirements` compiles (also with `-std=c89 -pedantic-errors`) and runs with the observable behaviour of §7.12.
- [ctarget.layout] W structs, arrays, unions and optionals have the layouts of §5 in the generated C; a layout disagreement with the C compiler must fail the C build.
- [ctarget.no_c_ub] No C undefined behaviour is reachable from safe W code: every implicit W check is performed before the operation it guards, so C signed overflow, invalid shifts, out-of-range float conversions and out-of-object pointer arithmetic never happen.
- [ctarget.foreign] `#foreign` functions are called as ordinary C functions; the C toolchain resolves the symbol.
- [ctarget.threads] The `c` target runs parallel-loop chunks and tasks in order on the calling thread (§15). [later] An optional threads backend.
- [ctarget.std_caller] An executable of the `c` target built without `--test` (`build.driver.test`) writes no `called from` line under `trap.report.std_caller`: finding that call needs a record of the current call site kept before every call outside `std`, a cost the `c` target pays only in test builds. Built with `--test`, it writes the line as every backend does.
- [ctarget.stack] C stack exhaustion need not be detected (C offers no portable way): on the `c` target, exceeding the C stack is outside this specification. Native targets detect it (trap `stack overflow`).
- *Note:* the prelude, macro layer, 64-bit integer emulation and runtime of the `c` target are described in `design.md` §13.1.

## 15. Concurrency [later]

There are two structured concurrency constructs, both fork-join and both executed by a thread pool capability: the **parallel loop** (§15.1) and the **task block** (§15.4). Each body or task is a **parallel region**. [par.longlived] Long-lived concurrency (threads that outlive a statement, channels, messages) does not exist yet (`design.md` §15): programs use poll loops, fork-join batches and explicit state machines, and the model is to be decided as a language question before the standard library needs background work (std-plan L8). Errors in this section are located at the first token of the offending expression or statement.

### 15.1 Parallel loops

```
parallel(pool) for i in 0..n { … }
parallel(pool) for x, i in xs reduce(+) total reduce(max) biggest { … }
parallel(pool) for i in 0..n worker(w, scratch) { … }
```

- [par.loop.pool] `pool` is a `*thread.Pool` capability (§18.2) (E0559). The statement completes when every iteration has completed. Iterations may run in any order and concurrently. `ForHead` forms are those of §8.6.
- [par.loop.chunks] **Chunking (deterministic):** the iteration space of `n` iterations is split into chunks of `G = max(1, ceil(n / 256))` consecutive iterations (so at most 256 chunks). Chunks are scheduled on the pool with work stealing; iterations within a chunk run in order on one worker. Implementations without threads (the `c` target, compile time) run chunks in order on the current thread.
- [par.loop.exits] `break` and `return` in the body are errors (E0550); `continue` ends the iteration. A trap in any iteration terminates the program as usual (§17).

### 15.2 Frozen shared data

Within a parallel region, a **captured** variable is a variable or parameter declared outside the region and referenced inside it (the pool and `scratch` expressions of the statement header are evaluated before the region and are not captures). **All memory reachable from captured variables is frozen for the duration of the statement**: nothing writes it and nothing frees it, except the own-slot writes and reductions below. The checker enforces this with these rules.

[par.shared.def] *Mutable-reference types* are types from which a `*T`, `[]T` or `any` is reachable through fields, elements, payloads and optionals (`string` and function values are not mutable references). An expression is **shared** if it is: a captured variable; a selection, index, slice or dereference of a shared expression; a `for` binding over a shared sequence; a call to a pure function (§9.8) with at least one shared argument, if the result type is a mutable-reference type; or a region-local variable of mutable-reference type to which a shared value is ever assigned (decided flow-insensitively per region: one pass to a fixed point over the region's locals).

1. [par.shared.readonly] **Captured variables are read-only:** they cannot be assigned or addressed, except reduction variables (rule 5) (E0551).
2. [par.shared.no_write] **No writes through shared references:** an assignment or compound assignment whose target place is reached by dereferencing (explicitly, by auto-deref, or by slice indexing) a shared expression is an error, except own-slot writes (rule 3) (E0552).
3. [par.shared.own_slot] **Own-slot writes.** A captured slice `out` may be written as `out[k] = e`, `out[k] op= e`, or `out[k].f… = e` (field and array selections only, no further dereference), where `k` is the loop's index binding (`i` in `for i in a..b`, or `i` in `for x, i in out`) used unmodified. Inside the loop `out` may be used only as `out[k]`. The element type `E` of `out` may be **any** type, provided no *other* captured variable's type can reach a `[]E` or `*E` through references (treating `any` as reaching every type). If the check fails, `E` must be **tear-free** (built only from integers, floats, `bool`, `rune`, enums, `Error`, function values, and arrays/structs/optionals of these). Values stored into `out[k]` are no longer constrained after the statement. Any violation is E0553.
4. [par.shared.pure_only] **Shared values flow only into pure code.** A shared value of mutable-reference type may be read in place, bound to a region local (which becomes shared), compared, passed to `len`, stored into an own slot, and passed as an argument to a **pure** function. It may not be passed to an impure function, stored anywhere else, or used as a `for &x` sequence (E0554). Shared values of other types are immutable and may be used freely.
5. [par.reduce.rules] **Reductions.** A variable named in a `reduce` clause must be a local declared outside the loop. In the body it may appear only as `total op= e` (for `+ * & | ^`) or `total = min(total, e)` / `total = max(total, e)`. Permitted types: integers and floats (`& | ^` integers only). Any violation is E0555.
   [par.shared.own_chunk] **Own chunks.** In `for k in 0..m` a captured slice `out` may also be used as the exclusive argument `out[k*G .. min((k+1)*G, n)]` (written exactly so, with `G` and `n` loop-invariant locals, constants or captured integers, and `k` unmodified), passed to any function, pure or not, if its element type is plain data (no mutable references, `par.shared.def`). The subslices of different iterations are disjoint by construction, so no run-time check is needed; inside the loop `out` may be used only in this form. Any violation is E0553.
   [par.reduce.semantics] Each chunk accumulates into a private copy initialised to the identity (`0` for `+ | ^`, `1` for `*`, all ones for `&`, the type's maximum for `min`, minimum for `max`); after the loop, `total = total op p0 op p1 … op p_last` in chunk order, deterministic regardless of thread count and scheduling. Integer overflow in a partial or the combination traps (`overflow`).
6. [par.shared.atomics] **Atomics.** A shared reference to an `Atomic(T)` may be passed to the atomic operations of §15.6, which are the only shared writes permitted besides own slots.
7. [par.shared.worker] **The worker context** (§15.3) and values allocated through it are not shared.

*Note:* why this is sound is explained in `design.md` §9.

### 15.3 Worker contexts

```
parallel(pool) for i in 0..len(items) worker(w, scratch) {
    out[i] = summarise(w, items[i])       // summarise may allocate with w.alloc
}
```

- [par.worker.binding] `worker(w, scratch)` binds `w: *thread.Worker` in the region; `scratch` must be an expression of type `*thread.Scratch` (E0559; it is evaluated once, before the region, and is not captured). `thread.Worker` is `struct { pub index: int; pub alloc: *Allocator }`: `index` is the worker's number (`0 ≤ index < thread.count(pool)`), and `alloc` is that worker's arena in `scratch`.
- [par.worker.unshared] `w` is per worker and is not shared: it may be passed to impure functions. Each worker arena is used by one worker at a time; when an arena needs a new chunk, the runtime serialises the call to `scratch`'s parent allocator.
- [par.worker.lifetime] **Lifetime:** memory allocated through `w.alloc` belongs to `scratch` and outlives the statement. It is freed only when the caller calls `thread.scratch_reset(scratch)` (bumping the arena generations) or `thread.scratch_release(scratch)`. Freeing an individual block of a worker arena is a no-op.
- [par.worker.busy] `scratch` is created by the caller: `thread.scratch(parent: *Allocator, pool: *thread.Pool, chunk_size: int) -> (thread.Scratch, Error)`. A `Scratch` used by two parallel statements at the same time traps (`scratch busy`).

### 15.4 Task blocks

```
lo, hi := xs[..mid], xs[mid..]
parallel(pool) {
    sort(lo)
    sort(hi)
}
e1, e2 := ok, ok
parallel(pool) worker(w, scratch) {
    e1 = build_index(w, a)
    e2 = build_index(w, b)
}
```

- [par.task.form] Each statement of the block is a **task**; tasks run concurrently, and the block completes when all have completed. A task must be a call statement, or an assignment `x = f(…)` / `x, y = f(…)` / `_ = f(…)` whose targets are locals declared before the block (E0556). [par.task.targets] Each such local is assigned by exactly one task and not otherwise mentioned in the block (E0557).
- [par.task.region] Each task is a parallel region: its arguments are evaluated in the task, and §15.2 applies with "captured" meaning every variable declared outside the block. With a `worker` clause, `w` is that task's worker context.
- [par.task.exclusive] **Exclusive arguments.** A task may additionally pass a captured slice or pointer to an impure function if (a) its element/pointee type is not a mutable-reference type, and (c) no non-exclusive argument of *another* task has a type that can reach a `[]E` or `*E` through references (E0558 if (a) or (c) fails); and (b) at run time, before any task starts, the memory ranges of all exclusive arguments of all tasks are pairwise disjoint (otherwise the block traps `overlap`).
- [par.task.order] Execution order of tasks is unspecified; results are deterministic because tasks cannot observe each other. Without threads, tasks run in order.

### 15.5 Threads

[par.threads.regions] Each worker thread has its own frame region (§14.6) and instrumentation buffer (§23.1). *Note:* the Linux runtime design (`clone`, futexes, no libc) is in `design.md` §9.

### 15.6 Atomics

[par.atomic.api] `std/atomic` provides `Atomic($T: type) -> type` for integer types and `bool`, with `load`, `store`, `add`, `sub`, `and`, `or`, `xor`, `swap`, `compare_swap(p, expected, new) -> (T, bool)`, all sequentially consistent. They take `p: *Atomic(T)`.

## 16. Asserts

```
assert(i < len(xs))
assert(n > 0, "need at least one item, got %", n)
audit(is_sorted(xs))
```

- [assert.eval] `assert(cond)` / `assert(cond, "fmt", args…)` is always evaluated, in every build mode. If `cond` is false, it traps (`assert`) with the source location of the `assert` keyword, the source text of `cond`, and the formatted message.
- [assert.audit] `audit(…)` is the same, but evaluated only when audits are enabled (§20). Disabled audits are not evaluated and **never** assumed. An audit that fails reports kind `assert`.
- [assert.cond.bool] The condition must be `bool` (E0609). [assert.pure] Condition and arguments must be pure (`fn.contract.pure`).
- [assert.format.literal] The message must be a string literal (E0610 at the first message argument).
- [assert.format.count] Each `%` in the message is replaced by the next argument; `%%` is a literal `%`. The number of `%` placeholders must equal the number of arguments (E0611 at the message literal).
- [assert.format.types] An argument may have any type except a compile-time-only one (`ct.only.types`; E0612 at the argument). The arguments are formatted (`trap.format.values`) only on failure.
- [assert.assume] After `assert(c)`, the optimiser may assume `c` (`opt.assert.facts`).

## 17. Traps

### 17.1 Trap conditions

[trap.kinds] The trap kinds and their conditions:

| Kind | Condition |
|---|---|
| `assert` | an `assert` or enabled `audit` condition is false |
| `requires` | a precondition is false (blames the caller) |
| `ensures` | a postcondition is false (blames the callee) |
| `panic` | `panic(…)` was called |
| `bounds` | index not in `[0, len)`; slice bounds not `0 ≤ lo ≤ hi ≤ len` |
| `string boundary` | string slice bound not on a code point boundary |
| `stale` | generation mismatch on access: use after free, after arena reset, after frame exit |
| `poison` | access through a poison pointer, or call of a poison function (§5.21) |
| `placeholder` | `return` with `_` executed with an `ok` error (§9.4) |
| `overflow` | `+ - *`, unary `-`, `abs`, compound assignment, or reduction result not representable |
| `division` | integer `/` or `%` by zero; `MIN / -1`; `MIN % -1` |
| `shift` | shift count negative or ≥ bit width |
| `cast` | `cast` value out of range, NaN to integer, not an enum member, not a scalar value |
| `unwrap` | `unwrap(none)` |
| `any type` | `from_any` type id mismatch |
| `bad free` | free of a stale, static, frame, or non-start-of-allocation reference |
| `frame region` | frame region exhausted (§14.6) |
| `stack overflow` | call stack exhausted (`limit.rt.calls`) |
| `exit code` | `main` returned a value outside `0…255` |
| `overlap` | [later] exclusive task arguments overlap (§15.4) |
| `scratch busy` | [later] a `thread.Scratch` used by two parallel statements at once (§15.3) |

[trap.kinds.ub] Undefined behaviour of unsafe code (§14.9) may, but need not, trap; such a trap may have an implementation-defined kind.

[trap.kinds.only] A conforming implementation reports no other trap kinds than those of the table, except under `trap.kinds.ub` and `build.driver.run_foreign`. (An implementation's reports of its own internal errors are not trap kinds: a program that triggers one shows a defect of the implementation.)

### 17.2 Trap behaviour

- [trap.path.runtime] All traps go through one runtime panic path that belongs to the runtime, not to `System`.
- [trap.path.flush] It first flushes output that the program has written to the runtime's own `stdout`/`stderr` writers but that is still buffered (buffers held in W data structures, such as a user-level buffered writer, are program data and are not flushed).
- [trap.path.report] It then writes the trap report to the process's standard error (file descriptor 2), then writes instrumentation output (§23.6), then terminates the process.
- [trap.path.test] In a test run (`w test`, or an executable of `w build --test`, `build.driver.test`) a trap in a test ends only that test: its report is written to standard output, as part of the run's output (`test.output.format`), not to standard error, and the run continues with the next test (`test.run.isolated`).
- [trap.path.no_unwind] Defers do not run. Nothing is unwound.
- [trap.exit.status] The process terminates abnormally as by `SIGABRT` (a POSIX shell reports status 134); on a platform without signals it exits with status 134. The driver's `w run` exits with status 134 after a trap on every backend.
- [trap.report.format] **Report format.** The report consists of these lines, each ending in LF, in this order:

  ```
  trap: <kind>: <message>
    at <path>:<line>:<col> in <function>
    condition: <source text>
    called from <path>:<line>:<col>
  ```

  - [trap.report.at] `<path>` is the display path (`diag.loc.path`), `<line>:<col>` the trap location (§17.3), `<function>` the display name (§9.9) of the function containing that location (for `requires`, the callee).
  - [trap.report.condition] The `condition:` line is present exactly for `assert` (including audits), `requires` and `ensures` (and for `trap.report.eval` when the original trap had one); the source text is the condition's source from the first byte of its first token to the last byte of its last token, with each line break and the indentation after it replaced by one space. For a condition in spliced code whose first token's position is not direct (`macro.loc.direct`), the text is `ast.format` of the condition (§24.3).
  - [trap.report.called_from] The `called from` line is present exactly in the two cases below. It gives the location of the first token of a call expression. It is required on every backend (`opt.inline.reports`), except under `ctarget.std_caller`.
    - For `requires`, unless the function was called by the runtime (`main`, a test): the call in the caller.
    - [trap.report.std_caller] For any other trap whose location (§17.3) is in a function of a `std` module, if a function outside `std` on the call chain of the trap made a call: the innermost such call, the same call site as a leak report's (`test.output.format`). A function outside `std` called by std code (a function value passed to `sort.sort`) is on the chain like any other:

      ```
      main (user) --call A--> sort.sort (std) --> ... --> less (user) --call B--> list.reserve (std)
                                                                              trap: "called from" B
      ```

      A trap located outside `std` has no `called from` line, even when std code called its function.
  - [trap.report.backtrace] An implementation may append a backtrace: a line `  backtrace:` followed by lines that each begin with four spaces. The backtrace is not observable behaviour (§7.12). It may also append, before the backtrace, the line `  trace of the error being handled (CODE):` followed by lines that each begin with four spaces: the trace of the held record (§10.4), if a record is held; CODE is the held record's error name, and the line ends in `handled:` when that record is lost.
  - [trap.report.expansion] For a trap in spliced code (§24.6), an implementation may write, after the lines above and before any backtrace, lines that each begin with `  in the expansion of `, `  written by the quote at ` or `  written at `, saying where the code came from. These lines are not observable behaviour (§7.12).
- [trap.report.query] A trap statement (`ct.trap.stmt`) whose trap is a failing type-builtin query has kind `requires`: message `precondition failed`, the location of the first token of the builtin call in the containing function, and the condition line with the requirement: `type_info(T).record != none`, `type_info(T).enumeration != none`, `type_info(T).tagged != none` or `type_info(T).function != none` (for `field_info`, `member_info`, `variant_info`, and `param_info`/`result_info`), or `0 <= i && i < N` for an index out of range. There is no `called from` line.
  - [trap.report.query.computed] A failing query computed when executed (in a compile-time-only function) reports in the same form (E0901 at compile time, with that report).
- [trap.report.clause] A trap statement whose trap is a call of an instantiation with a violated compile-time clause gives the report of that call's entry: kind `requires`, message `precondition failed`, the location of the first token of the clause, in the callee's display name (e.g. `main.sum(f64)`), the clause's condition line, and `called from` the first token of the call.
- [trap.report.eval] A trap statement whose trap is a trapping evaluation (a constant, `#run`, type-position, `generic.arg.eval` or signature evaluation) gives the report that its compile-time trap had: the kind and message of the original trap; the location and condition of the innermost compile-time site; the display name of the innermost function; then the compile-time `called from` lines, and a last `called from` the first token of the statement.
- [trap.ct.error] At compile time, a trap is a compile error (E0901, `ct.trap.error`).

### 17.3 Trap locations and messages

[trap.loc.rules] The trap location is:

| Trap | Location |
|---|---|
| an implicit check of an expression (arithmetic, shift, index, slice, dereference, auto-dereferencing selection, string comparison, `cast`, `abs`, `unwrap`, `from_any`) | the first token of that expression |
| a check performed by an assignment's store (`a[i] = x`, `p.f = x`) | the first token of the target place |
| any check of a compound assignment `p op= e` | the first token of the statement |
| an element access of a `for` loop | the first token of the sequence expression |
| `assert`, `audit` | the `assert`/`audit` keyword |
| `panic` | the `panic` identifier |
| `requires`, `ensures` | the first token of the clause's expression |
| `placeholder` | the `return` keyword |
| `poison` call, `frame region`, `stack overflow` | the first token of the call expression (for `frame region` and `stack overflow`: whichever call could not be completed) |
| `bad free` raised by a runtime-provided allocator | the first token of the call through the allocator's `free` function value |
| `exit code` | the name `main` in its declaration (function `main.main`) |
| a reduction combination [later] | the `reduce` keyword |
| a type-builtin query that fails (`trap.report.query`) | the first token of the call |
| a trap statement (`ct.trap.stmt`) | as `trap.report.query`, `trap.report.clause` and `trap.report.eval` say |

[trap.loc.generated] For constructs of spliced code (§24.4), every location of this table, and the `called from` location, is taken by `macro.loc.rule`.

[trap.msg.table] The message is (where `T` is the canonical type name of the operand type, `V`, `I`, `N`, `LO`, `HI` are values in decimal, `F` a float formatted by `trap.format.float`):

| Kind | Message |
|---|---|
| `assert` | `assertion failed` (assert) or `audit failed` (audit) when there is no message; otherwise the formatted message |
| `requires` / `ensures` | `precondition failed` / `postcondition failed` |
| `panic` | the formatted message |
| `bounds` | `index I out of range for length N`; for a slice `slice LO..HI out of range for length N` (with omitted bounds filled in) |
| `string boundary` | `index I is not on a code point boundary` (the first offending bound, `lo` before `hi`) |
| `stale` | `reference expects generation G, H header has generation F`, where `H` is `heap`, `frame` or `static`, followed by ` (the local's frame has ended)` for a frame header or ` (retired)` for a retired heap header |
| `poison` | `access through a poison reference` / `call of a poison function` |
| `placeholder` | `return with _ and an ok error` |
| `overflow` | `result of OP does not fit in T`, where `OP` is the operator (`+`, `-`, `*`; for a compound assignment the operator without `=`), `unary -` or `abs` |
| `division` | `division by zero` (for `/`), `remainder by zero` (for `%`), or `V / -1 does not fit in T` / `V % -1 does not fit in T` |
| `shift` | `shift count V is out of range for T` |
| `cast` | `V does not fit in T` (integer, rune or enum source); `V is not a value of enum T`; `V is not a Unicode scalar value`; `NaN cannot be converted to T`; `F is out of range for T` |
| `unwrap` | `unwrap of none` |
| `any type` | `any holds A, not B` (canonical names of the dynamic and the requested type) |
| `bad free` | `free of static data`; `free of a reference to a local (frame header)`; `double free (header generation G is no longer live)`; `free of a reference that is not the start of its allocation`; `free of a block this allocator did not allocate` |
| `exit code` | `main returned V, outside 0...255` |

- [trap.msg.impl_defined] Implementation-defined, and not observable behaviour: the generation numbers `G` and `F` in `stale` and `bad free` messages, the dynamic type name `A` when it is the data of a runtime-provided capability (`generic.any.host`), and the whole message of `frame region` and `stack overflow` traps (whether and where those resource traps occur is implementation-defined within `limit.rt.calls` and `limit.rt.frames`).
- [trap.format.values] **Formatting a value**: the one rule by which the messages of `assert`, `audit` and `panic` (each `%` replaced by its argument; `%%` produces `%`), the `std/check` macros and `fmt.write_any` (§18.4) write a value. A value is written by its type (the base type of a `distinct` type, except that a `distinct` pointer, `any` or function type is written by its own name):
  - integers in decimal (with `-` for negative values); floats by `trap.format.float` for the value's own width; `bool` as `true`/`false`; an `Error` as `error_name(e)`;
  - a `string` (and `bytes`) verbatim and a `rune` as its UTF-8 encoding; an enum value as its member name (`type.enum.closed`);
  - an optional as `none`, or as its value written as the optional would be;
  - an array or slice as `[`, its elements separated by `, `, `]`: `[1, 2]`, `[]`;
  - a struct as `.{`, its fields in declaration order as `name = value` separated by `, `, `}`: `.{x = 1, y = 2}`, `.{}`;
  - a union as `.` and the name of its variant, then the payload in parentheses if the variant has one: `.circle(2.5)`, `.empty`;
  - a pointer, `rawptr`, `any` or function value as `<` + its type's canonical name (`type.name.canonical`) + `>`: `<*main.P>`. Pointers are not followed, so writing a value never traps on one.
  - [trap.format.nested] An element, field or payload is written by the same rule, except that a `string` is written as a string literal that denotes it (as `fmt.quoted` writes it, `std.fmt.wrappers`), a `rune` as a rune literal (`'x'`, with the escapes of `fmt.quoted` and `\'` for `'`), and an enum value as `.` and its member name: `.{name = "ada", suit = .hearts, c = 'x'}`.
  - [trap.format.depth] An optional, array, slice, struct or union nested more than 32 levels deep inside the value is written as `...` (a slice can refer to memory that contains it).
- [trap.format.float] **Float format** (also used by `fmt.write_float`, §18.4): NaN is `nan`; infinities are `inf` and `-inf`. Otherwise take the shortest decimal significand `d₁d₂…dₙ` (1 ≤ n ≤ 17) such that the value `d₁.d₂…dₙ × 10ᵉ`, correctly rounded to the float's width, equals the value (for each n, the candidate is the value correctly rounded to n significant digits; the first n that reads back exactly is used), with trailing zeros of the significand removed. Then, with sign `-` for negative values including `-0.0`:
  - if `-5 ≤ e < 17`: positional notation with at least one digit on each side of the `.`: `0.001`, `1.5`, `100.0`, `-0.0`;
  - otherwise: `d₁.d₂…dₙ` (or `d₁.0` when n = 1) followed by `e`, the sign of the exponent (`+` or `-`) and at least two exponent digits: `1.0e+20`, `2.5e-07`.
- [trap.format.float.exact] The text depends only on the value and its width: for `f32` the candidates are read back by rounding them directly to `f32` (rounding to `f64` first and then to `f32` can give a different value), and an implementation must not depend on the host's C library conversions for it, so every implementation and target produces the same text.

## 18. Program entry and the core library

The library's sources (`std/`) are part of the conformance environment (`conf.impl.std`). This section gives the API — signatures and contracts — that programs, and conformance tests, may rely on; a function's documented behaviour is normative, its implementation is not. Functions not listed here are internal to their module even if `pub`. The library reference in `docs/std/`, generated from the doc comments of `std/` (`lex.comment.doc`), is informative: it documents these modules and the ones this section does not list.

### 18.0 Library sources and the implementation

What of `std/` an implementation compiles as shipped, what it supplies itself, and what it may replace:

```
std/                      compiled from the shipped sources (std.src.kept), except:
  raw, ast, lint, prof    + the bodies of the functions tagged raw.supplied (std.src.supplied)
  ast, lint               + internal declarations the implementation may replace (std.src.internal)
  rt, rt/report           the reference compiler's runtime: not the library (std.src.runtime)
```

- [std.src.kept] Every module of `std/` except those of `std.src.runtime` is part of the library: an implementation compiles its shipped sources unchanged (`conf.impl.std`) apart from what `std.src.supplied` and `std.src.internal` allow. This includes modules internal to the library, such as `std/rt/flt` (exact float formatting and parsing, imported by `std/fmt` and `std/str`) and `std/rt/value` (`trap.format.values`, imported by `std/fmt`). A library module's behaviour is that of its sources where §18 says nothing else.
- [std.src.supplied] The bodies of the functions whose declarations carry the tag `raw.supplied` (`#tag raw.supplied`, in `std/raw` itself `#tag supplied`; §6.6) are supplied by the implementation; in the sources each body is a placeholder that an implementation does not run (it returns a fixed value, does nothing, panics or calls itself). Their signatures and their `requires` and `ensures` clauses are as written, and their behaviour is the one the referenced sections give: every function of `std/raw` (§18.5); the primitives of `std/ast` (§18.10, §24.3: `node`, `make`, `ident`, `value`, `decl_of`, the tag queries `type_tag` …); the queries of `std/lint`'s view (§18.11: `expansion`, `expr_type`, `callee`, `tag`, …); `prof.now` and `prof.record` (§18.12). The tag marks the declarations for readers and tools; like every tag it has no meaning in the language (`decl.tag.inert`). The other `pub` functions of these modules (`ast.present`, `ast.text`, `ast.join`, `lint.target`, `lint.loc`, …) are W code on top of these and are compiled as shipped, except under `std.src.internal`.
- [std.src.internal] The internal (non-`pub`) declarations of `std/ast` and `std/lint`, and the fields of `lint.View`, belong to the implementation: it may replace them, provided every `pub` declaration keeps the behaviour §18.10, §18.11 and §24 give it. So does all of `std/rt/value`, provided `fmt.write_any` writes values by `trap.format.values` (w1's writes from a table of the program's types that its code generators build, reached through the module's `raw.supplied` functions). This covers how an implementation runs a lint over a module (`lint.when`) and how `ast.text`, `ast.join`, `ast.parse_expr`, `ast.parse_list`, `lint.target` and `lint.loc` reach the compiler. *Note:* the internal functions tagged `raw.supplied` are w1's: `ast.cat`, `ast.parse` and the `std/lint` hooks `items`, `item`, `path`, `target_of`, `position`, `emit` and `heap` (as are those of its runtime `std/rt`). w1 runs a lint by calling the internal `run_lint(l, m)` once per module (m is its module number) at compile time.
- [std.src.runtime] `std/rt` and `std/rt/report` are not part of the library. They are the reference compiler's runtime: `std/rt` is the runtime of its compiled targets, built on its own intrinsics and, on the C target, on the C shim in `std/rt/c` (`head.h`, `body.c`), and `std/rt/report` writes the text of trap reports, test results, leak reports and instrumentation output, which §17.2–17.3, §19 and §23.6 specify. An implementation may replace or omit them; a program that imports them is not portable, and conformance tests do not. Code of the runtime is not part of the program (`mod.program`).

### 18.1 Entry point

```
main :: fn(sys: *System) -> int
```

- [entry.main.sig] The root module must declare `main` with exactly this signature (`pub` is not required). `main` may also be a constant naming a function of that type declared elsewhere (`main :: run`); the program then runs that function. A missing `main` is an error (E0002 at line 1, column 1 of the root module's first file in sorted order); a `main` with any other type is an error (E0003 at the name).
- [entry.main.run] The runtime constructs the `System` (§18.2), calls `main`, and exits with the returned status, which must be in `0…255` (otherwise trap `exit code`). Nothing runs before `main` (there are no module initialisers, since there are no module variables).
- [entry.main.exit_flush] When `main` returns, the runtime flushes its `stdout` and `stderr` writers, writes instrumentation output (§23.6), and exits with the status. If a write of the runtime's `stdout` failed — this flush, or an earlier one of its buffer, or a write that reached the system directly — the runtime then writes the line `PROGRAM: write error: REASON` to `stderr`, where `PROGRAM` is the name the process was started under (`w` itself under `w run`) and `REASON` describes the first failure (e.g. `No space left on device`), and exits with status 1 if `main` returned 0 (another status is kept). This is what C programs using gnulib's `close_stdout` do; a program that checks its own writes sees only the failures of writes that reached the system, since the buffer hides the others. A broken pipe is not special: the runtime does not ignore `SIGPIPE`, so the program ends by that signal. The same holds when a test build (`w build --test`) ends.
- [entry.sys.valid] `sys` is valid for the whole run. All capabilities given to `main` are safe to use from the main thread; [later] inside parallel regions, capabilities are frozen shared data (§15.2) and so can reach only pure code; a region allocates through its worker context (§15.3).

### 18.2 `System`

[core.system.def] `System` is defined in `std/core`; `System` and `Allocator` are also universe aliases.

```
pub System :: struct {
    pub args:    []string       // program arguments; args[0] is the program path
    pub alloc:   *Allocator     // general-purpose heap
    pub stdin:   *Reader
    pub stdout:  *Writer
    pub stderr:  *Writer
    pub fs:      *Fs
    pub clock:   *Clock
    pub process: *Process
    pub random:  *Random
    pub threads: *ThreadPool    // [later]
    pub net:     *Net           // [later]
    pub ui:      *UiPlatform    // [later]
}
```

- [core.system.args] `args[0]` is the program path as given to the runtime (for `w run`, the path of the root module's file or directory as given on the command line); the remaining elements are the program arguments, in order.
- [core.system.random] `random` gives random bytes: the runtime's from the system's entropy source (`core.random.fill`); in `w test` a fixed sequence (`test.system`).
- [core.system.user] A program passes on only what each function needs. Tests and tools may build their own `System` (all fields are `pub`), e.g. with an in-memory `Fs`.

### 18.3 Capability types (`std/core`)

[core.cap.form] Every capability is a struct of a `data: any` plus function values. The library wraps each in plain functions (`io.write_str(w, s)` calls `w.write_str(w.data, s)`).

[core.cap.optional] Capabilities grow without breaking the capabilities programs build themselves: a member added to a capability type after its first version has an optional function type `?fn(…)` (zeroable, so a composite literal may leave it out, and its zero value `none` means "not provided"). The library's wrapper of such a member returns `Unsupported` (or, where the member is an optimisation, does the work another way) when it is `none`; the runtime's capabilities may provide it or not. `Allocator.resize` is the first such member; `Fs.stat`, `Fs.mkdir`, `Fs.rename`, `Clock.sleep`, `Process.spawn` and `Process.wait` followed.

```
pub Allocator :: struct {
    pub data:  any
    // size >= 0; align is a power of two <= 4096. Fails with OutOfMemory.
    pub alloc: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error)
    // block has the addr and header this allocator's alloc returned and is
    // still live; its size may be smaller (mem.alloc.free_size).
    pub free:  unsafe fn(data: any, block: raw.Block)
    // Optional (core.alloc.resize): block (as for free) gets new_size >= 0
    // bytes in place.
    pub resize: ?unsafe fn(data: any, block: raw.Block, new_size: int) -> bool
}

pub Reader :: struct {
    pub data: any
    // Returns 0 at end of stream.
    pub read: fn(data: any, buf: []u8) -> (n: int, err: Error)
}

pub Writer :: struct {
    pub data:      any
    // Writes all bytes or fails.
    pub write:     fn(data: any, b: []u8) -> Error
    pub write_str: fn(data: any, s: string) -> Error
}

pub File     :: struct { pub handle: u64 }
pub OpenMode :: enum { read; write_create; append; write_executable }

// The detail type of a plain Error result (§10.5).
pub NoDetail :: struct {}

// The detail of every fallible Fs member (§10.5), shown by show_fs (below).
pub FsOp     :: enum { open; close; read; write; size; remove; list_dir; stat; mkdir; rename }
#tag shown_by(FsDetail, show_fs)
pub FsDetail :: struct {
    pub op:   FsOp
    pub path: string     // the path argument; "" for the handle-based members
    pub os:   int        // implementation-defined OS error number; 0 if none
}

pub FileKind :: enum { file; dir; other }
pub FileInfo :: struct {
    pub kind:     FileKind
    pub size:     int       // bytes; 0 for a directory
    pub mtime_ns: i64       // last modification, ns since 1970-01-01T00:00:00Z
}

pub Fs :: struct {
    pub data:     any
    pub open:     fn(data: any, path: string, mode: OpenMode) -> (File, Error(FsDetail))
    pub close:    fn(data: any, f: File) -> Error(FsDetail)
    pub read:     fn(data: any, f: File, buf: []u8) -> (n: int, err: Error(FsDetail))
    pub write:    fn(data: any, f: File, b: []u8) -> Error(FsDetail)
    pub size:     fn(data: any, f: File) -> (n: int, err: Error(FsDetail))
    pub remove:   fn(data: any, path: string) -> Error(FsDetail)
    pub list_dir: fn(data: any, a: *Allocator, path: string) -> ([]string, Error(FsDetail))
    pub stat:     ?fn(data: any, path: string) -> (FileInfo, Error(FsDetail))
    pub mkdir:    ?fn(data: any, path: string) -> Error(FsDetail)
    pub rename:   ?fn(data: any, from: string, to: string) -> Error(FsDetail)
}

pub Clock :: struct {
    pub data:      any
    pub monotonic: fn(data: any) -> i64    // nanoseconds, arbitrary origin
    pub wall:      fn(data: any) -> i64    // nanoseconds since 1970-01-01T00:00:00Z
    pub sleep:     ?fn(data: any, ns: i64) // core.clock.sleep
}

pub Stdio :: enum { inherit; null; pipe }
pub Command :: struct {
    pub path:   string      // without a '/': searched in PATH
    pub args:   []string    // the arguments after the program name
    pub env:    ?[]string   // NAME=VALUE entries; none: the parent's environment
    pub dir:    string      // the working directory; "": the parent's
    pub stdin:  Stdio
    pub stdout: Stdio
    pub stderr: Stdio
}
pub Child      :: struct { pub pid: int; pub fs: *Fs; pub stdin: File; pub stdout: File; pub stderr: File }
pub ExitStatus :: struct { pub code: int; pub signal: int }
pub ProcOp     :: enum { spawn; wait }
#tag shown_by(ProcDetail, show_proc)
pub ProcDetail :: struct {
    pub op:   ProcOp
    pub path: string     // the command's path; "" for wait
    pub os:   int        // implementation-defined OS error number; 0 if none
}

pub Process :: struct {
    pub data:  any
    pub env:   fn(data: any, name: string) -> ?string   // result valid for the whole run
    pub spawn: ?fn(data: any, cmd: Command) -> (Child, Error(ProcDetail))
    pub wait:  ?fn(data: any, c: Child) -> (ExitStatus, Error(ProcDetail))
}

pub Random :: struct {
    pub data: any
    pub fill: fn(data: any, buf: []u8) -> Error         // all of buf, or an error
}

pub OutOfMemory      :: error "out of memory"
pub NotFound         :: error "not found"
pub AlreadyExists    :: error "already exists"
pub PermissionDenied :: error "permission denied"
pub IsDirectory      :: error "is a directory"
pub NotDirectory     :: error "not a directory"
pub InvalidArgument  :: error "invalid argument"
pub InvalidUtf8      :: error "invalid UTF-8"
pub IoFailure        :: error "input/output failure"
pub Unsupported      :: error "operation not supported"

pub End               :: error "end of stream"
pub UnexpectedEof     :: error "unexpected end of input"
pub InvalidData       :: error "invalid data"
pub LimitExceeded     :: error "limit exceeded"
pub ChecksumMismatch  :: error "checksum mismatch"
pub Timeout           :: error "timed out"
pub WouldBlock        :: error "operation would block"
pub ConnectionRefused :: error "connection refused"
pub ConnectionReset   :: error "connection reset"
pub Closed            :: error "closed"
```

- [core.errors.shared] The errors of `std/core` are the library's shared codes: a module whose function fails with one of these conditions returns the `std/core` error (re-exported under the same name, e.g. `fs.NotFound`) rather than an error of its own. `End` is the clean end of a pull API's input, and `UnexpectedEof` an input that ends in the middle of an item.

- [core.writer.str] Writers have separate byte and string entry points so that writing a `string` never requires viewing its bytes as a mutable `[]u8`.
- [core.stream.error] `Reader.read` and `Writer.write` return a plain `Error`: a stream over a capability whose members have details (a file, [later] a socket) keeps the last detail in its own state, and the library that builds the stream offers it (e.g. [later] `net.stream_detail`). There is no detail union in `std/core`.
- [core.fs.detail] When a member of the runtime's `Fs` fails, its detail has `op` set to the member (`.open` for `open`, …) and `path` set to the path argument for `open`, `remove`, `list_dir`, `stat` and `mkdir`, and to `from` for `rename` (`""` for the others). `os` is implementation-defined (an OS error number, or 0 where the implementation has none); programs and conformance tests must not depend on it.
- [core.fs.list_dir] The runtime's `list_dir` returns the names of the directory's entries other than `.` and `..`, in byte-wise ascending order (`str.compare`).
- [core.fs.modes] `open` with `.read` opens an existing file for reading; `.write_create` creates the file, or truncates an existing one, for writing; `.append` creates it if needed and writes at its end; `.write_executable` is `.write_create`, and the file is executable afterwards (`core.fs.executable`).
- [core.fs.executable] After a successful `open` with `.write_executable`, the file may be executed by everyone who may read it (on POSIX systems: an execute bit is added for each read bit of the file's mode; the read bits of a new file follow the system's defaults, e.g. the umask). On a system without execute permissions the mode is `.write_create`.
- [core.fs.errors] When a member of the runtime's `Fs` fails, its error is the first that applies of:

  | condition | error |
  |---|---|
  | the path contains a NUL byte, or the `File` is not open (never returned by `open`, or closed) | `InvalidArgument` |
  | the path, or a directory on it, does not exist — in every `OpenMode`, and for `remove` and `list_dir` | `NotFound` |
  | a component of the path before the last is not a directory, or `list_dir`'s path names a file that is not a directory | `NotDirectory` |
  | `open`'s path names a directory (in every mode), or `rename`'s `to` names a directory and `from` does not | `IsDirectory` |
  | `mkdir`'s path exists | `AlreadyExists` |
  | the system denies the access | `PermissionDenied` |
  | `list_dir`'s allocator fails, or the system is out of memory | `OutOfMemory` |
  | the system does not provide the operation | `Unsupported` |
  | any other failure | `IoFailure` |

  The mapping is the same in every implementation and backend (on POSIX systems: `ENOENT` → `NotFound`, `ENOTDIR` → `NotDirectory`, `EISDIR` → `IsDirectory`, `EACCES` and `EPERM` → `PermissionDenied`, `ENOMEM` → `OutOfMemory`, `EINVAL` → `InvalidArgument`, `EEXIST` → `AlreadyExists`, `ENOSYS` → `Unsupported`, anything else → `IoFailure`). `remove` removes a file or an empty directory. `stat` reports what the path names, following symbolic links; `mkdir` creates a directory whose parent exists; `rename` renames `from` to `to`, replacing a file at `to`. The `Process` members fail by the same table (`core.proc.spawn`).
- [core.clock.sleep] The runtime's `sleep(data, ns)` returns after at least `ns` nanoseconds of the monotonic clock (for `ns > 0`; at once otherwise); it first flushes the runtime's `stdout` buffer.
- [core.random.fill] The runtime's `Random.fill` fills all of `buf` with bytes from the system's entropy source (on Linux `getrandom`; elsewhere e.g. `/dev/urandom`), or fails with `IoFailure`.
- [core.proc.spawn] The runtime's `spawn(data, cmd)` starts the program `cmd.path` — when the path contains no `/`, the first directory of the parent's `PATH` (default `/usr/local/bin:/bin:/usr/bin`; an empty entry is `.`) that holds an executable of that name — with the arguments `cmd.path` followed by `cmd.args`, the environment `cmd.env` (the parent's when `none`), in the directory `cmd.dir` (the parent's when `""`). Each standard stream is the parent's (`.inherit`), the null device (`.null`), or a pipe (`.pipe`) whose other end is a new file of the runtime's `Fs` in the `Child` (`stdin` to write, `stdout`/`stderr` to read; handle 0 for the other streams). The `Child`'s `fs` is the runtime's `Fs` (the `fs` of the `System`), so its pipes are read, written and closed through `c.fs`. The runtime flushes its `stdout` buffer first, and no other file of the parent is inherited. Errors: an empty path or a NUL byte in a string is `InvalidArgument`; a program that does not exist (or no directory of `PATH` holds it) and a `cmd.dir` that does not exist are `NotFound`; the rest as `core.fs.errors` says (`PermissionDenied` for a file that may not be executed; `Unsupported` on a system without processes). On an error no process remains and no file was created.
- [core.proc.wait] The runtime's `wait(data, c)` waits for the child `c` to end and returns its `ExitStatus`: `code` the exit status (0…255) and `signal` 0 if it exited, `code` −1 and `signal` the signal number if a signal ended it. Waiting for a pid that is not a child that has not been waited for is `InvalidArgument`.
- [core.proc.detail] When a `Process` member fails, its detail has `op` set to the member, `path` to `cmd.path` for `spawn` (`""` for `wait`), and an implementation-defined `os` (as `core.fs.detail`).
- [core.alloc.runtime] The runtime's `alloc` honours the allocator contract (§14.8) and traps `bad free` (`mem.free.checks`) on double, interior, static and frame frees and on blocks it did not allocate.

### 18.4 Core library signatures

[std.core.api] The modules below provide at least these declarations, with the stated contracts:

```
// std/mem
pub OutOfMemory :: core.OutOfMemory
pub new        :: fn(a: *Allocator, v: $T) -> (*T, Error)
pub make       :: fn(a: *Allocator, n: int) -> ([]$T, Error)     // T from the expected type (generic.infer.expected_results)
                      requires n >= 0
                      requires is_zeroable(T)
pub make_fill  :: fn(a: *Allocator, n: int, v: $T) -> ([]T, Error)  requires n >= 0
pub grow       :: fn(a: *Allocator, s: []$T, n: int, fill: T) -> ([]T, Error)  requires n >= len(s)
                      // length n, the rest filled: in place if a.resize can (core.alloc.resize),
                      // else a new allocation that copies s and frees it on success
pub free       :: fn(a: *Allocator, p: *$T)
pub free_slice :: fn(a: *Allocator, s: []$T)          // s must start its allocation; empty s is a no-op
pub copy       :: fn(dst: []$T, src: []T)             requires len(dst) >= len(src)
pub Arena           :: struct { … }                   // internal fields
pub arena           :: fn(parent: *Allocator, chunk_size: int) -> Arena  requires chunk_size > 0
pub arena_allocator :: fn(ar: *Arena) -> Allocator
pub arena_reset     :: fn(ar: *Arena)                 // invalidates every pointer into the arena
pub arena_release   :: fn(ar: *Arena)                 // returns all chunks to the parent
pub Tracking           :: struct { … }                // leak-counting wrapper, internal fields
pub tracking           :: fn(parent: *Allocator) -> Tracking
pub tracking_allocator :: fn(t: *Tracking) -> Allocator
pub live_blocks        :: fn(t: *Tracking) -> int     // allocations not yet freed
pub live_bytes         :: fn(t: *Tracking) -> int
pub Profiling           :: struct { … }               // [later] §23.7
pub profiling           :: fn(parent: *Allocator) -> Profiling              // [later]
pub profiling_allocator :: fn(p: *Profiling) -> Allocator                  // [later]

// std/str
pub InvalidUtf8   :: core.InvalidUtf8
pub InvalidData   :: core.InvalidData
pub LimitExceeded :: core.LimitExceeded
pub Writer       :: core.Writer
pub Detail       :: struct { pub offset: int; pub expected: string }    // where the input is wrong, and what it needed (std.str.detail)
pub show         :: fn(w: *Writer, err: Error, d: Detail) -> Error      // "byte OFFSET: MSG" (std.str.show)
pub from_bytes   :: fn(a: *Allocator, b: []u8) -> (string, Error(Detail))   // InvalidUtf8
pub view_bytes   :: unsafe fn(b: []u8) -> (string, Error(Detail))      // no copy; caller must not mutate b while viewed
pub to_bytes     :: fn(a: *Allocator, s: string) -> ([]u8, Error)
pub clone        :: fn(a: *Allocator, s: string) -> (string, Error)
pub free         :: fn(a: *Allocator, s: string)
pub compare      :: fn(x: string, y: string) -> int                     // <0, 0, >0 (byte-wise)
pub find         :: fn(s: string, sub: string) -> ?int                  // byte offset of the first occurrence
pub find_last    :: fn(s: string, sub: string) -> ?int                  // byte offset of the last occurrence
pub count        :: fn(s: string, sub: string) -> int   requires len(sub) > 0   // non-overlapping, from the start
pub starts_with  :: fn(s: string, prefix: string) -> bool
pub ends_with    :: fn(s: string, suffix: string) -> bool
pub cut          :: fn(s: string, sep: string) -> (before: string, after: string, found: bool)  // around the first sep; s, "", false if none
pub trim         :: fn(s: string) -> string                             // without leading and trailing ASCII white space
pub trim_prefix  :: fn(s: string, prefix: string) -> string             // s if it does not start with prefix
pub trim_suffix  :: fn(s: string, suffix: string) -> string
pub Split        :: struct { … }                                        // iterators: internal fields (std.str.iter)
pub split        :: fn(s: string, sep: string) -> Split   requires len(sep) > 0
pub split_next   :: fn(it: *Split) -> ?string
pub Fields       :: struct { … }
pub fields       :: fn(s: string) -> Fields
pub fields_next  :: fn(it: *Fields) -> ?string
pub Lines        :: struct { … }
pub lines        :: fn(s: string) -> Lines
pub lines_next   :: fn(it: *Lines) -> ?string
pub rune_count   :: fn(s: string) -> int
pub valid_utf8   :: fn(b: []u8) -> bool                                 // as from_bytes checks
pub encode_rune  :: fn(dst: []u8, r: rune) -> int      requires len(dst) >= 4   // UTF-8 of r; returns 1 to 4
pub equal_fold_ascii :: fn(x: string, y: string) -> bool                // equal with A-Z and a-z identified
pub to_lower_ascii   :: fn(a: *Allocator, s: string) -> (string, Error)
pub to_upper_ascii   :: fn(a: *Allocator, s: string) -> (string, Error)
pub join         :: fn(a: *Allocator, parts: []string, sep: string) -> (string, Error)
pub replace      :: fn(a: *Allocator, s: string, old: string, new: string) -> (string, Error)  requires len(old) > 0
pub parse_int    :: fn(s: string, base: int) -> (i64, Error(Detail))    requires base >= 2 && base <= 36
pub parse_uint   :: fn(s: string, base: int) -> (u64, Error(Detail))    requires base >= 2 && base <= 36
pub parse_float  :: fn(s: string) -> (f64, Error(Detail))
pub decode       :: fn(s: string, i: int) -> (r: rune, size: int)       requires 0 <= i && i < len(s)
pub Builder      :: struct { … }                                        // internal fields
pub builder      :: fn(a: *Allocator) -> Builder
pub append       :: fn(b: *Builder, s: string) -> Error
pub append_rune  :: fn(b: *Builder, r: rune) -> Error
pub append_int   :: fn(b: *Builder, x: i64) -> Error
pub builder_writer :: fn(b: *Builder) -> Writer         // appends; write fails with InvalidUtf8 unless its bytes continue UTF-8 (a sequence may span writes; one left cut short becomes U+FFFD)
pub builder_len  :: fn(b: *Builder) -> int              // bytes appended so far
pub builder_reset :: fn(b: *Builder)                    // empties b, keeps its buffer
pub finish       :: fn(b: *Builder) -> string        // transfers the buffer; b becomes empty (a later builder_release does nothing); free with str.free
pub builder_release :: fn(b: *Builder)                 // frees the buffer; b becomes empty

// std/io
pub Reader :: core.Reader
pub Writer :: core.Writer
pub Unsupported :: core.Unsupported
pub End :: core.End
pub UnexpectedEof :: core.UnexpectedEof
pub LimitExceeded :: core.LimitExceeded
pub read      :: fn(r: *Reader, buf: []u8) -> (n: int, err: Error)
pub write     :: fn(w: *Writer, data: []u8) -> Error
pub write_str :: fn(w: *Writer, s: string) -> Error
pub unsupported_reader :: fn(data: any) -> Reader             // std.cap.unsupported
pub unsupported_writer :: fn(data: any) -> Writer
pub read_full :: fn(r: *Reader, buf: []u8) -> Error            // std.io.read_full
pub read_all  :: fn(r: *Reader, a: *Allocator, limit: int) -> ([]u8, Error)  requires limit >= 0   // std.io.read_all
pub copy      :: fn(dst: *Writer, src: *Reader, buf: []u8) -> (n: int, err: Error)  requires len(buf) > 0
pub count_writer :: fn(count: *int) -> Writer                  // keeps nothing; adds the bytes written to count.*
pub BytesReader  :: struct { pub b: []u8; pub pos: int }       // reads b from pos on
pub bytes_reader :: fn(br: *BytesReader) -> Reader
pub list_writer  :: fn(l: *list.List(u8)) -> Writer            // appends to l

// std/fs
pub Fs :: core.Fs
pub File :: core.File
pub OpenMode :: core.OpenMode
pub NotFound :: core.NotFound
pub NotDirectory :: core.NotDirectory
pub IsDirectory :: core.IsDirectory
pub PermissionDenied :: core.PermissionDenied
pub InvalidArgument :: core.InvalidArgument
pub IoFailure :: core.IoFailure
pub Unsupported :: core.Unsupported
pub Detail :: core.FsDetail
pub Op     :: core.FsOp
pub Writer :: core.Writer
pub open      :: fn(f: *Fs, path: string, mode: OpenMode) -> (File, Error(Detail))
pub close     :: fn(f: *Fs, file: File) -> Error(Detail)
pub read      :: fn(f: *Fs, file: File, buf: []u8) -> (n: int, err: Error(Detail))
pub write     :: fn(f: *Fs, file: File, data: []u8) -> Error(Detail)
pub size      :: fn(f: *Fs, file: File) -> (n: int, err: Error(Detail))
pub remove    :: fn(f: *Fs, path: string) -> Error(Detail)
pub read_all  :: fn(f: *Fs, a: *Allocator, path: string) -> ([]u8, Error(Detail))
pub write_all :: fn(f: *Fs, path: string, data: []u8) -> Error(Detail)
pub list_dir  :: fn(f: *Fs, a: *Allocator, path: string) -> ([]string, Error(Detail))
pub free_list :: fn(a: *Allocator, names: []string)
pub show      :: fn(w: *Writer, err: Error, d: Detail) -> Error         // "OP PATH: MSG"
pub unsupported :: fn(data: any) -> Fs
pub FileKind :: core.FileKind
pub FileInfo :: core.FileInfo
pub AlreadyExists :: core.AlreadyExists
pub InvalidUtf8 :: core.InvalidUtf8
pub stat      :: fn(f: *Fs, path: string) -> (FileInfo, Error(Detail))  // Unsupported without the member
pub mkdir     :: fn(f: *Fs, path: string) -> Error(Detail)
pub rename    :: fn(f: *Fs, from: string, to: string) -> Error(Detail)
pub exists    :: fn(f: *Fs, path: string) -> bool                      // stat succeeds
pub read_text :: fn(f: *Fs, a: *Allocator, path: string) -> (string, Error(Detail))   // std.fs.helpers
pub copy_file :: fn(f: *Fs, from: string, to: string, buf: []u8) -> Error(Detail)  requires len(buf) > 0
pub mkdir_all :: fn(f: *Fs, path: string) -> Error(Detail)
pub remove_all :: fn(f: *Fs, a: *Allocator, path: string) -> Error(Detail)
pub temp_dir  :: fn(f: *Fs, r: *core.Random, a: *Allocator, parent: string) -> (string, Error(Detail))

// std/fmt — "%" is replaced by the next argument, "%%" is a literal "%"
pub placeholders :: fn(format: string) -> int                       // pure
pub print     :: fn(w: *Writer, format: string, args: ..any) -> Error
                     requires placeholders(format) == len(args)       // checked at compile time for literal formats
pub append    :: fn(b: *str.Builder, format: string, args: ..any) -> Error
                     requires placeholders(format) == len(args)
pub sprint    :: fn(a: *Allocator, format: string, args: ..any) -> (string, Error)
                     requires placeholders(format) == len(args)       // a new string; free with str.free
pub write_any :: fn(w: *Writer, a: any) -> Error                       // one value, as print formats it
pub write_int   :: fn(w: *Writer, x: i64) -> Error
pub write_uint  :: fn(w: *Writer, x: u64) -> Error
pub write_float :: fn(w: *Writer, x: f64) -> Error
pub write_rune  :: fn(w: *Writer, r: rune) -> Error
pub Out       :: struct { … }                                        // keeps its writer's first error (std.fmt.out)
pub out       :: fn(w: *Writer) -> Out
pub put       :: fn(o: *Out, format: string, args: ..any)
                     requires placeholders(format) == len(args)
pub out_error :: fn(o: *Out) -> Error
pub out_writer :: fn(o: *Out) -> Writer
// the wrappers (std.fmt.wrappers): values that write_any writes as stated
pub Wrapped   :: struct { … }                                      // every wrapper's type
pub hex       :: fn(x: $T) -> Wrapped                                  // any integer type
pub hex_width :: fn(x: $T, digits: int) -> Wrapped   requires digits >= 1 && digits <= 16
pub hex_bytes :: fn(b: []u8) -> Wrapped
pub pad       :: fn(width: int, v: ..any) -> Wrapped   requires len(v) == 1
pub fixed     :: fn(x: f64, digits: int) -> Wrapped  requires digits >= 0 && digits <= 40
pub quoted    :: fn(s: string) -> Wrapped
pub custom    :: fn(v: any, write: fn(w: *Writer, v: any) -> Error) -> Wrapped

// std/time — durations and times are nanoseconds in an i64
pub NS :: 1; pub US :: 1000; pub MS :: 1000_000; pub S :: 1000_000_000; pub MIN :: 60 * S; pub H :: 60 * MIN
pub monotonic_ns :: fn(c: *Clock) -> i64
pub wall_ns      :: fn(c: *Clock) -> i64
pub since        :: fn(c: *Clock, t0: i64) -> i64                     // monotonic_ns(c) - t0
pub sleep        :: fn(c: *Clock, ns: i64) -> Error                   // Unsupported without Clock.sleep
pub unsupported  :: fn(data: any) -> Clock
pub Date     :: struct { pub year: int; pub month: int; pub day: int }    // std.time.civil
pub Weekday  :: enum { monday; tuesday; wednesday; thursday; friday; saturday; sunday }
pub DateTime :: struct { pub date: Date; pub hour: int; pub minute: int; pub second: int;
                         pub nanosecond: int; pub offset: int }           // offset: minutes east of UTC
pub Detail   :: str.Detail
pub is_leap       :: fn(year: int) -> bool
pub days_in_month :: fn(year: int, month: int) -> int   requires month >= 1 && month <= 12
pub valid_date    :: fn(d: Date) -> bool
pub valid         :: fn(t: DateTime) -> bool
pub days_of       :: fn(d: Date) -> i64      requires valid_date(d)    // days since 1970-01-01
pub date_of       :: fn(days: i64) -> Date
pub weekday       :: fn(d: Date) -> Weekday  requires valid_date(d)
pub from_unix     :: fn(sec: i64, nsec: int, offset: int) -> DateTime
                         requires nsec >= 0 && nsec < 1000_000_000 && offset > -1440 && offset < 1440
pub from_unix_ns  :: fn(ns: i64, offset: int) -> DateTime   requires offset > -1440 && offset < 1440
pub to_unix       :: fn(t: DateTime) -> i64  requires valid(t)       // seconds; nanosecond not counted
pub to_unix_ns    :: fn(t: DateTime) -> (i64, Error)  requires valid(t)   // LimitExceeded outside i64
pub format_rfc3339 :: fn(w: *Writer, t: DateTime) -> Error   requires valid(t) && t.date.year >= 0 && t.date.year <= 9999
pub parse_rfc3339  :: fn(s: string) -> (DateTime, Error(Detail))      // std.time.rfc3339
pub show           :: fn(w: *Writer, err: Error, d: Detail) -> Error  // as str.show

// std/proc
pub Command :: core.Command; pub Stdio :: core.Stdio; pub Child :: core.Child
pub ExitStatus :: core.ExitStatus; pub Detail :: core.ProcDetail; pub Op :: core.ProcOp
pub Writer :: core.Writer
pub env     :: fn(p: *Process, name: string) -> ?string
pub spawn   :: fn(p: *Process, cmd: Command) -> (Child, Error(Detail))      // Unsupported without the member
pub wait    :: fn(p: *Process, c: Child) -> (ExitStatus, Error(Detail))
pub success :: fn(st: ExitStatus) -> bool                                   // st.code == 0
pub Output  :: struct { pub status: ExitStatus; pub stdout: []u8 }
pub run     :: fn(p: *Process, a: *Allocator, cmd: Command, limit: int) -> (Output, Error(Detail))
                   requires limit >= 0 && cmd.stdin != .pipe                // std.proc.run
pub show    :: fn(w: *Writer, err: Error, d: Detail) -> Error              // "OP PATH: MSG"
pub unsupported :: fn(data: any) -> Process

// std/diag — sinks for tools that report several diagnostics per call
pub Writer :: core.Writer
pub Loc  :: struct { pub file: string; pub line: int; pub col: int }
pub Sink :: struct {
    pub data:   any
    pub report: fn(data: any, err: Error, loc: Loc, msg: string)   // strings valid only during the call
}
pub report    :: fn(d: *Sink, err: Error, loc: Loc, msg: string)
pub writer_sink :: fn(w: *Writer) -> Sink                            // prints "file:line:col: msg" lines

// std/errors — showing an error with its detail, causes, lists of errors; nothing allocates
pub Writer     :: core.Writer
pub ShownBy    :: fn($D: type) -> type         // core.ShownBy(D): struct { pub f: fn(w: *Writer, err: Error, d: D) -> Error }
pub shown_by   :: fn($D: type, f: fn(w: *Writer, err: Error, d: D) -> Error) -> ShownBy(D)   // core.shown_by
pub show       :: fn(w: *Writer, err: Error, d: $D) -> Error      // every level, one per line
pub show_one   :: fn(w: *Writer, err: Error, d: $D) -> Error      // the first level
pub Cause      :: fn($D: type) -> type         // struct { pub err: Error; pub d: D }
pub is         :: fn(err: Error, d: $D, target: Error) -> bool       requires target != ok
pub find       :: fn(d: $D, $T: type) -> ?T
pub depth      :: fn(d: $D) -> int
pub show_level :: fn(w: *Writer, err: Error, d: $D, i: int) -> (level: Error, write_err: Error)
                      requires 0 <= i && i < depth(d)
pub List       :: fn($D: type) -> type         // struct { pub items: []Cause(D); pub n: int; pub dropped: int }
pub list       :: fn(buf: []Cause($D)) -> List(D)                    requires len(buf) > 0
pub add        :: fn(l: *List($D), err: Error, d: D)                 requires err != ok
pub first      :: fn(l: *List($D)) -> Error
pub show_list  :: fn(w: *Writer, l: *List($D)) -> Error
// std/core (with §18.3): std's formatters (and `ShownBy`, `shown_by`: see std/errors)
pub show_fs    :: fn(w: *Writer, err: Error, d: FsDetail) -> Error    // fs.show
pub show_proc  :: fn(w: *Writer, err: Error, d: ProcDetail) -> Error  // proc.show

// std/c — C interop helpers (§14.12)
pub int :: i32
pub long :: i64
pub size_t :: u64
pub cstring :: fn(a: *Allocator, s: string) -> ([]u8, Error)
pub addr :: unsafe fn(b: []u8) -> rawptr
```

[std.bits.api] `std/bits`: bit operations on every unsigned integer type `T` (`u8`, `u16`, `u32`, `u64`, `uint`); W is the bit width of `T`. All are pure.

```
pub is_unsigned :: fn($T: type) -> bool           // the constraint of the functions below
pub clz      :: fn(x: $T) -> int   requires is_unsigned(T)   // zero bits above the highest one bit; W for 0
pub ctz      :: fn(x: $T) -> int   requires is_unsigned(T)   // zero bits below the lowest one bit; W for 0
pub popcount :: fn(x: $T) -> int   requires is_unsigned(T)   // one bits
pub rotl     :: fn(x: $T, k: int) -> T  requires is_unsigned(T)  // rotate left by k mod W (k may be negative)
pub rotr     :: fn(x: $T, k: int) -> T  requires is_unsigned(T)  // rotl(x, -k)
pub bswap    :: fn(x: $T) -> T     requires is_unsigned(T)   // the bytes in reverse order
```

[std.math.api] `std/math`: exact operations on `f64`. All are pure.

```
pub INF        :: 1.0 / 0.0                            // +infinity
pub is_nan     :: fn(x: f64) -> bool
pub is_inf     :: fn(x: f64) -> bool                   // +inf or -inf
pub copysign   :: fn(x: f64, y: f64) -> f64            // |x| with the sign bit of y
pub floor      :: fn(x: f64) -> f64                    // largest integer <= x
pub ceil       :: fn(x: f64) -> f64                    // smallest integer >= x
pub trunc      :: fn(x: f64) -> f64                    // toward zero
pub round      :: fn(x: f64) -> f64                    // nearest; halfway cases away from zero
pub round_even :: fn(x: f64) -> f64                    // nearest; halfway cases to even
pub sqrt       :: fn(x: f64) -> f64                    // correctly rounded
pub fma        :: fn(x: f64, y: f64, z: f64) -> f64    // x * y + z with one rounding
```

[std.meta.api] `std/meta`: functions over `type_info` (§13.7). They are compile-time-only (`ct.only.fn`): they are called where code runs at compile time.

```
pub field_index     :: fn(t: type, name: string) -> int    // the index of t's field name; -1 if none or t is not a struct
pub field_count     :: fn(t: type) -> int                  // type_info(t).record
                           requires type_info(t).record != none
pub member_count    :: fn(t: type) -> int                  // type_info(t).enumeration's members
                           requires type_info(t).enumeration != none
pub variant_count   :: fn(t: type) -> int                  // type_info(t).tagged
                           requires type_info(t).tagged != none
pub offset_of       :: fn(t: type, name: string) -> int    // field_info(t, field_index(t, name)).offset
                           requires field_index(t, name) >= 0
pub is_c_compatible :: fn(t: type) -> bool                 // ffi.ctype.def
```

- [std.math.exact] Each `std/math` function returns the IEEE 754 result of its operation (roundToIntegral for the rounding functions, `squareRoot`, `fusedMultiplyAdd`, `copySign`) in round-to-nearest-even: `sqrt` and `fma` are correctly rounded (`fma` rounds the exact `x * y + z` once, including into the subnormal range and to ±inf on overflow), the rounding functions are exact. The sign of a zero result is IEEE's: the rounding functions keep the sign of `x` (`floor(-0.0)` and `ceil(-0.5)` are `-0.0`), `sqrt(-0.0)` is `-0.0`, `fma` returns `-0.0` for an exact zero result only when `x * y` is a negative zero and `z` is `-0.0` (an exact cancellation gives `+0.0`). A NaN operand, `sqrt` of a number below zero, and `fma` of an infinity times zero give a NaN (its payload is unspecified, as for arithmetic, `type.float.ieee`); infinities propagate as in IEEE. The result is the same in compile-time evaluation, interpreters and every target. For `f32`, `cast(f32, math.sqrt(cast(f64, x)))` and the rounding functions through `f64` are exact `f32` operations (an `f64` square root rounded to `f32` is correctly rounded).
- [std.fmt.write_any] `fmt.write_any` (and so `print`, `append` and `sprint`) writes the value `a` refers to by `trap.format.values` (so `0.1f32` is written `0.1`, an enum as its member name, a struct as `.{x = 1, y = 2}`), and a wrapper as `std.fmt.wrappers` says. Only the number of arguments is checked at compile time (by the `requires` clause); their types are not ([later] `@fmt.print` interpolation, §18.13, expands to typed `write_*` calls and so checks them). [std.fmt.to_any] A value whose `any` was made by `to_any` (not by passing it to a `..any` parameter) is written as `<` + `any_type_name(a)` + `>` if the program passes no value of an enum, optional, array, slice, struct, union or `distinct` type to a `..any` parameter anywhere; which of the two is implementation-defined. *(So an implementation may leave the code that writes aggregates out of a program that never passes one; the `data` of a capability is such a value.)*
- [std.fmt.wrappers] A wrapper is a value that `write_any` writes in a form its function chooses; the format string has no options. `hex(x)` writes the integer `x` (of any integer type) in lowercase hexadecimal without a prefix, with `-` before a negative value; `hex_width(x, n)` the same with zeros in front to at least `n` digits. `hex_bytes(b)` writes two lowercase hexadecimal digits per byte of `b`. `pad(width, v)` writes `v` as `write_any` writes it, preceded (`width > 0`) or followed (`width < 0`) by spaces to make at least `abs(width)` code points; it refers to the caller's copy of `v` (`fn.variadic.any`). `fixed(x, d)` writes `x` in decimal with exactly `d` digits after a `.` (none and no `.` for `d = 0`), the exact value of `x` rounded to the nearest such number, ties to even, with `-` if the sign bit of `x` is set (also when it rounds to zero); a NaN or infinity is written as `write_float` writes it. `quoted(s)` writes a string literal (§2.10) that denotes `s`: `"`, then each byte of `s` with LF, CR, HT, NUL, `\` and `"` as `\n`, `\r`, `\t`, `\0`, `\\`, `\"`, the other bytes below 0x20 and 0x7F as `\x` and two lowercase hexadecimal digits, and every other byte unchanged, then `"`. `custom(v, f)` is written by calling `f(w, v)`. `sprint(a, format, …)` returns, in a new allocation from `a`, the text `print` would write.
- [std.fmt.out] `fmt.out(w)` is an output whose error is `ok`. `put(o, format, …)` writes to `w` what `print(w, format, …)` would when `o`'s error is `ok`, and then sets `o`'s error to `print`'s result; when it is not `ok`, `put` writes nothing. `out_error(o)` returns `o`'s error. `out_writer(o)` is a `Writer` whose `write` and `write_str` do the same with the bytes or string they are given (calling the member of `w`) and return `o`'s error afterwards.
- [std.io.read_full] `io.read_full(r, buf)` reads until `buf` is full and returns `ok`. If `r` reports its end first, it returns `End` when no byte was read and `UnexpectedEof` otherwise; a read error is returned as it is.
- [std.io.read_all] `io.read_all(r, a, limit)` reads `r` until it reports its end and returns the bytes read, in a new allocation from `a`. If `r` holds more than `limit` bytes it returns `LimitExceeded` (having read at most `limit + 1`); a read error or `OutOfMemory` is returned as it is. On every error nothing it allocated remains allocated.
- [std.fs.detail] `fs.open`, `close`, `read`, `write` and `list_dir` forward the capability's detail (`core.fs.detail`). When `fs.read_all` fails, `op` is the step that failed (`.open`, `.size` or `.read`; a failed allocation, and a file that ends early with `IoFailure`, report `.read`), `path` is its path argument, and `os` is that step's. `fs.write_all` is the same with the steps `.open`, `.write` and `.close`.
- [std.fs.show] `fs.show(w, err, d)` writes `OP PATH: MSG` to `w`, where OP is the member name of `d.op` (`open`, `list_dir`, …), PATH is `d.path` and MSG is `error_message(err)`; when `d.path` is empty, PATH and the space before it are left out. It writes no newline and does not include `d.os` (which is implementation-defined); it returns the writer's error.
- [std.fs.helpers] `fs.read_text` is `read_all` followed by the UTF-8 check of `str.view_bytes` (`InvalidUtf8`, op `.read`; nothing remains allocated). `copy_file` copies through the caller's buffer (open and read report `from`, write and close `to`). `mkdir_all` creates `path` and each missing directory above it (a prefix ending before a `/`), succeeding when they exist as directories and failing with `NotDirectory` (op `.mkdir`) when one names something else. `temp_dir` creates and returns `parent/w-` followed by 16 lowercase hexadecimal digits of 8 bytes from `r`, trying again (at most 100 times) when the name exists.
- [std.fs.remove_all] `fs.remove_all` removes a file, a symbolic link or a directory with everything in it, and succeeds when `path` does not exist. It calls `remove(path)` first and succeeds when that succeeds or fails with `NotFound`; it lists `path`, removes each entry the same way and then calls `remove(path)` again only when the first `remove` failed with an error other than `PermissionDenied` and `stat(path)` reports a directory. So a symbolic link is removed, never followed (the operating system's `remove` unlinks a link, while its `stat` follows it); otherwise the first `remove`'s error is the result.
- [std.time.civil] Civil time is the proleptic Gregorian calendar with year 0 (1 BC) and negative years, days of 86 400 seconds (no leap seconds). `days_of(d)` is the number of days from 1970-01-01 to `d` and `date_of` its inverse; `weekday` follows from 1970-01-01 being a Thursday. `from_unix(sec, nsec, offset)` is the civil time, at `offset` minutes east of UTC, of the instant `sec` seconds and `nsec` nanoseconds after 1970-01-01T00:00:00Z, and `to_unix(t)` the seconds of the instant `t` denotes (`t.nanosecond` aside); `from_unix_ns` and `to_unix_ns` do the same with one count of nanoseconds (rounding toward −∞).
- [std.time.rfc3339] `format_rfc3339(w, t)` writes `YYYY-MM-DDTHH:MM:SS`, then if `t.nanosecond != 0` a `.` and its nine digits without trailing zeros, then `Z` for offset 0 or the sign and `HH:MM` of the offset. `parse_rfc3339(s)` accepts exactly that form with any number (at least one) of fraction digits (digits after the ninth are ignored), `t` for `T` and `z` for `Z`, and `±HH:MM` offsets with HH ≤ 23 and MM ≤ 59; month, day, hour, minute and second must be valid (no leap second). Otherwise it fails with `InvalidData` and `offset` the index of the first byte that does not fit the form (`len(s)` if `s` ends early), or for a field out of range the index of the field (5 month, 8 day, 11 hour, 14 minute, 17 second; the offset's hours or minutes).
- [std.proc.run] `proc.run(p, a, cmd, limit)` spawns `cmd` with `stdout` replaced by a pipe, reads the pipe (through the `Child`'s `fs`) until its end, closes it, waits, and returns the status and the bytes read (in a new allocation from `a`). If the output exceeds `limit` bytes it stops reading, closes the pipe, waits, and returns `LimitExceeded`; a failed read or allocation is returned likewise; these errors have op `.wait` and `cmd.path`. On every error nothing it allocated remains allocated.
- [std.proc.show] `proc.show(w, err, d)` writes `OP PATH: MSG` like `fs.show` (`spawn` or `wait`; PATH and its space are left out when empty).
- [std.str.utf8_detail] When `str.from_bytes` or `str.view_bytes` fails with `InvalidUtf8`, the detail's `offset` is the byte offset in `b` of the first byte of the first sequence that is not well-formed UTF-8.
- [std.str.detail] `str.Detail` is the detail of every `std/str` error except `OutOfMemory`; `d.expected` is `""` or a static text that names what the input should have had at `d.offset` (set as `std.str.parse` and `std.str.parse_float` say; `""` for every other error). `show(w, err, d)` writes `byte OFFSET: MSG` to `w`, where OFFSET is `d.offset` in decimal and MSG is `error_message(err)`, or `byte OFFSET: expected EXPECTED` when `d.expected` is not `""`; it writes no newline and returns the writer's error.
- [std.str.parse] `str.parse_int(s, base)` accepts exactly an optional `+` or `-` followed by one or more digits of `base` (`0`–`9`, then `a`–`z` or `A`–`Z` for the values 10–35), and returns their value, negated for `-`; `parse_uint` accepts the digits alone. If the value is outside `i64` (`u64`), the error is `LimitExceeded` and `offset` is the index of the first digit at which the value of the digits up to it leaves the range. Otherwise, if `s` is not of that form, the error is `InvalidData` and `offset` is the index of the first byte that cannot continue a number of that form, or `len(s)` if `s` is a proper prefix of one; `expected` is `"a digit"` when no digit precedes `offset`, and `"a digit or the end"` otherwise.
- [std.str.parse_float] `str.parse_float(s)` accepts exactly an optional sign followed by `inf`, by `nan`, or by a decimal number: digits with at most one `.`, at least one digit, then optionally `e` or `E`, an optional sign and one or more digits. For a decimal number the result is what the FLOAT literal with the same digits, `.` and exponent denotes as an `f64` (`lex.float.round`: the nearest value, ties to even), negated for `-` (so `-0` and `-1e-400` are `-0.0`), on every implementation; if that literal would round to an infinity, the error is `LimitExceeded` with `offset` 0. `inf` is +∞ (−∞ after `-`) and `nan` a NaN. Malformed text is `InvalidData` with `offset` as in `std.str.parse`, and `expected` `"a digit"` when the number has no digit before `offset` or an exponent marker and sign have no digit after them (`""` otherwise). *(Every result of `fmt.write_float` reads back as the same value.)*
- [std.str.iter] The iterators return views into `s` and then `none`. `split(s, sep)` yields the pieces between the non-overlapping occurrences of `sep`, found from the start: one more piece than occurrences, so `split("", ",")` yields one empty piece. `fields(s)` yields the maximal runs of bytes that are not ASCII white space (space, HT, LF, VT, FF, CR; the bytes `trim` removes). `lines(s)` yields the pieces between LFs, each without one final CR, except that the empty piece after a final LF (or of an empty `s`) is not a line.
- [std.cap.unsupported] Each capability's module has a function that returns a capability whose members do nothing, with the given `data`: `fs.unsupported`'s members fail with `Unsupported` (their details have `op` set to the member, and `path` to the path argument where there is one), `io.unsupported_reader`'s `read` returns `0, Unsupported`, `io.unsupported_writer`'s members return `Unsupported`, `time.unsupported`'s members return 0, and `proc.unsupported`'s `env` returns `none`; their optional members are absent, so the wrappers of those fail with `Unsupported` (`time.sleep`, `proc.spawn`, `proc.wait`, `fs.stat`, …). A fake capability starts from one and replaces the members it implements, so a member added later (`core.cap.optional`) does not break it.
- [std.diag.writer_sink] `diag.writer_sink(w)` reports by writing `FILE:LINE:COL: MSG` and LF to `w`.
- [std.errors.walk] `is`, `find`, `depth`, `show_level` and `show` walk a detail `d` by its type, at compile time: they visit `d`, then in pre-order and declaration order the `pub` fields of structs, the payload of a union's active variant, an optional's payload, the elements of fixed-size arrays, and the `d` field of every **cause**, a value of a type made by `Cause`, whose `err` is not `ok`; a cause whose `err` is `ok` is skipped with everything in it. They do not follow pointers, slices, strings, `any`, function values or `distinct` types. The **levels** of an error `err` with detail `d` are `(err, d)` and then each cause the walk meets, as `(cause.err, cause.d)`, in walk order. A detail type whose walk can meet more than one cause without passing through one (several causes in one level, including an array of two or more elements that hold one; a union counts one variant at a time), or that holds a cause in a field that is not `pub`, is an error: E0921 by `macro.fail.report`, at the macro invocation in the body of the function that walks it, in its instantiation for that type. Several errors belong in a `List`.
- [std.errors.show] `show_one(w, err, d)` writes one level: `no error` if `err` is `ok`; otherwise, if `ast.type_tag(D, ShownBy(D))` is a tag `s` (`#tag errors.shown_by(D, f)` on the declaration of `D`, `decl.tag.value`), what `s.f(w, err, d)` writes; otherwise `error_message(err)`, and unless `D` is a struct with no `pub` fields other than causes (so `NoDetail`), a space and the value of `d` in the **fallback form**: a struct as `.{` then each `pub` field that is not a cause (nor an optional or array of causes) as `NAME = VALUE`, separated by `, `, then `}`; a union as `.NAME` for a payloadless variant or one whose payload is a cause, else `.NAME(VALUE)`; an optional as `none` or its payload's form; an array as `[`, the elements separated by `, `, `]`; every other value as `fmt.print(w, "%", v)` writes it, except that inside a struct, union or array a string or rune (or a value of a `distinct` type of one) is written quoted and an enum as `.NAME`, as `std.fmt.write_any` writes the parts of an aggregate (`trap.format.nested`). `show(w, err, d)` writes level 0 with `show_one`, then for each further level LF, two spaces, `caused by: ` and that level with `show_one`. Neither writes a newline at the end; both return the writer's first error and write nothing after it.
- [std.errors.query] `is(err, d, target)` is true iff `err == target` or some cause of the walk has `err == target`. `find(d, T)` is the first value of type `T` in walk order (`d` itself first), or `none`. `depth(d)` is the number of levels (1 and one per cause). `show_level(w, err, d, i)` writes level `i` as `show_one` does and returns that level's error and the writer's. All are pure except `show_level`, and none allocates.
- [std.errors.list] `list(buf)` is an empty list over the caller's `buf`. `add(l, err, d)` stores `Cause(D).{ err = err, d = d }` in the element of `l.items` at index `l.n` and increments `l.n` if `l.n < len(l.items)`, and otherwise increments `l.dropped`. `first(l)` is the `err` of the first item, or `ok` if `l.n` is 0. `show_list(w, l)` writes each recorded item as `show` does, separated by LF, then, if `l.dropped > 0`, LF and `and N more` with N = `l.dropped`; no newline at the end.
- [std.errors.trace] `errors.trace(buf)` is `err.trace.read`'s reader, with `Kind` (`origin`, `during`, `propagate`, `spawn`) and `Entry` (`kind`, `code`, `loc`, `function`). `write_trace(w)` writes nothing when `trace` returns no entries and `false`; otherwise one line per entry, beginning with four spaces, then `    while handling:` after each `during` entry that is not the last, and `    … earlier entries lost` when the trace is incomplete; it returns the writer's first error. `log.trace(lg, lv)` writes nothing below `lg.level` or with nothing held, and otherwise a log entry whose first line ends in `  trace of the error being handled (CODE):`, CODE the newest entry's error name (`:` alone when the held record is lost), followed by the lines of `write_trace`. The text of each entry line is implementation-defined.
- [std.errors.std_details] The detail types of std that have a `show` function name it with a formatter tag: `core.FsDetail` (`core.show_fs`, which `fs.show` is), `core.ProcDetail` (`core.show_proc`, which `proc.show` is), and the `Detail` of `str` (so `time.Detail`), `cli`, `path`, `bin`, `hex`, `base64` and `utf16`; for each, `errors.show_one` writes what the module's `show` writes.
- [std.contracts.pure] Functions documented as pure above, and every function whose implementation is pure by §9.8 (`str.compare`, `str.find`, `str.starts_with`, `str.decode`, `pool.valid`, `list.count`, `list.get`, `map.get`, `map.has`, `map.count`, `map.hash_int`, `map.hash_string`, …), may be used in contracts.

Library functions describe failures with detail results (§10.5). A function that finds several errors records them in an `errors.List` over the caller's storage and returns the first; `diag.Sink` is for tools that report several diagnostics per call (messages with source locations).

### 18.5 `std/raw`

[std.raw.api] All functions are `unsafe fn` intrinsics implemented by the compiler (`std.src.supplied`).

```
pub Supplied :: struct {}
pub supplied :: Supplied.{}        // the tag of the functions of std.src.supplied
pub Block :: struct { pub addr: rawptr; pub header: rawptr; pub size: int }
pub HEADER_SIZE :: 16
pub GEN_STATIC   : u32 : 0
pub GEN_RETIRED  : u32 : 0xFFFF_FFFF
pub FLAG_STATIC  : u32 : 1
pub FLAG_FRAME   : u32 : 2
pub FLAG_POISON  : u32 : 4

pub offset       :: unsafe fn(p: rawptr, n: int) -> rawptr
pub diff         :: unsafe fn(a: rawptr, b: rawptr) -> int
pub load         :: unsafe fn($T: type, p: rawptr) -> T
pub store        :: unsafe fn(p: rawptr, v: $T)
pub copy         :: unsafe fn(dst: rawptr, src: rawptr, n: int)     // overlapping allowed
pub fill         :: unsafe fn(dst: rawptr, byte: u8, n: int)
pub header_gen   :: unsafe fn(h: rawptr) -> u32
pub header_flags :: unsafe fn(h: rawptr) -> u32
pub header_size  :: unsafe fn(h: rawptr) -> int
pub bump_gen     :: unsafe fn(h: rawptr) -> bool     // gen += 1; false iff the header is now retired
pub make_ptr     :: unsafe fn($T: type, b: Block) -> *T              // size_of(T) <= b.size; gen read from header
pub make_slice   :: unsafe fn($T: type, b: Block, n: int) -> []T     // n*size_of(T) <= b.size
pub make_string  :: unsafe fn(b: Block, n: int) -> string            // bytes valid UTF-8, never written again
pub block_of     :: unsafe fn(p: *$T) -> Block                       // traps (stale) if p is stale
pub slice_block  :: unsafe fn(s: []$T) -> Block                      // traps (stale) if s is stale and non-empty
pub string_block :: unsafe fn(s: string) -> Block
```

```
pub syscall      :: unsafe fn(n: int, a0: int, a1: int, a2: int, a3: int, a4: int, a5: int) -> int
```

- [std.raw.syscall] `raw.syscall(n, a0, …, a5)` performs Linux system call number `n` with the six arguments and returns the kernel's result (a negative errno on failure) on the `linux-*` targets; on every other target (and at compile time) calling it traps (`panic`). Code that uses it selects it per target (`stmt.if.static`, `ct.build.target`). It is meant for the library's OS layers: std modules may use it, but never in a public API.

### 18.6 Generational handles (`std/pool`)

```
pub Handle  :: fn($T: type) -> type                   // 8 bytes {index: u32, gen: u32}, internal fields
pub Pool    :: fn($T: type) -> type                   // internal fields
pub init    :: fn(a: *Allocator) -> Pool($T)               // T from the expected type (generic.infer.expected)
pub release :: fn(p: *Pool($T))
pub add     :: fn(p: *Pool($T), v: T) -> (Handle(T), Error)
pub valid   :: fn(p: *Pool($T), h: Handle(T)) -> bool                  // pure
pub get     :: fn(p: *Pool($T), h: Handle(T)) -> *T  requires valid(p, h)
pub try_get :: fn(p: *Pool($T), h: Handle(T)) -> ?*T
pub remove  :: fn(p: *Pool($T), h: Handle(T))        requires valid(p, h)
pub count   :: fn(p: *Pool($T)) -> int
pub bits    :: fn(h: Handle($T)) -> u64              // for hashing and serialisation
```

- [std.pool.handle] `Handle(T)` is 8 bytes `{index: u32, gen: u32}` with internal fields; its zero value is never valid. Handles are plain data: zeroable, tear-free, comparable via `pool.bits`, and they stay valid when the pool grows.
- [std.pool.valid] `h` is **valid** iff it was returned by `add` on this pool and has not been passed to `remove` since. `remove` makes every outstanding handle to that slot invalid; the slot may be reused by a later `add` with a different handle.
- [std.pool.get] `get(p, h)` returns a checked `*T` into the pool's storage; that pointer becomes stale (trapping) when the pool grows or is released, so hold handles, not pointers. `try_get` returns `none` for an invalid handle. `count` is the number of valid handles.

### 18.7 Growable arrays (`std/list`)

```
pub List      :: fn($T: type) -> type            // internal fields; zero value is not valid (holds the allocator)
pub init      :: fn(a: *Allocator) -> List($T)                   // empty; allocates nothing; T from the expected type
pub release   :: fn(l: *List($T))                                 // frees the storage; l becomes empty
pub count     :: fn(l: *List($T)) -> int                          // pure
pub items     :: fn(l: *List($T)) -> []T                          // the elements in order; stale once the list grows or is released
pub push      :: fn(l: *List($T), v: T) -> Error                  // appends; OutOfMemory leaves l unchanged
pub pop       :: fn(l: *List($T)) -> T                 requires count(l) > 0
pub last      :: fn(l: *List($T)) -> T                 requires count(l) > 0   // the last element; pure
pub get       :: fn(l: *List($T), i: int) -> T         requires 0 <= i && i < count(l)
pub set       :: fn(l: *List($T), i: int, v: T)        requires 0 <= i && i < count(l)
pub insert    :: fn(l: *List($T), i: int, v: T) -> Error  requires 0 <= i && i <= count(l)   // shifts i.. up
pub remove_at :: fn(l: *List($T), i: int) -> T         requires 0 <= i && i < count(l)   // shifts i+1.. down
pub clear     :: fn(l: *List($T))                                 // count becomes 0; keeps the storage
pub reserve   :: fn(l: *List($T), n: int) -> Error  requires n >= 0 && is_zeroable(T)   // room for n more without allocating
pub push_slice :: fn(l: *List($T), xs: []T) -> Error              // appends xs in order; OutOfMemory leaves l unchanged
pub shrink    :: fn(l: *List($T), n: int)              requires 0 <= n && n <= count(l)   // count becomes n; keeps the storage
pub swap_remove :: fn(l: *List($T), i: int) -> T       requires 0 <= i && i < count(l)   // the last element moves to i
pub take      :: fn(l: *List($T)) -> []T                          // the elements, owning the storage (free with mem.free_slice); l becomes empty
```

- [std.list.any_type] The element type `T` may be any type, zeroable or not: the list only stores values it is given (`push`, `insert`, `set`).
- [std.list.contracts] The `requires` clauses above are the functions' actual preconditions (a violation traps `requires`, blaming the caller). (They are written over the internal `count` field in the source; the meaning is as shown.)

### 18.8 Hash maps (`std/map`)

```
pub KeyOps      :: fn($K: type) -> type     // struct { pub hash: fn(seed: u64, k: K) -> u64; pub eq: fn(a: K, b: K) -> bool }
pub Map         :: fn($K: type, $V: type, $ops: KeyOps(K)) -> type        // internal fields
pub init        :: fn(a: *Allocator) -> Map($K, $V, $ops)              // seed 0; K, V, ops from the expected type
pub init_seeded :: fn(a: *Allocator, seed: u64) -> Map($K, $V, $ops)
pub release     :: fn(m: *Map($K, $V, $ops))
pub count       :: fn(m: *Map($K, $V, $ops)) -> int                      // pure
pub put         :: fn(m: *Map($K, $V, $ops), k: K, v: V) -> Error         // insert or replace
pub reserve     :: fn(m: *Map($K, $V, $ops), n: int) -> Error  requires n >= 0 && is_zeroable(K) && is_zeroable(V)
pub get         :: fn(m: *Map($K, $V, $ops), k: K) -> ?V                  // pure
pub get_ptr     :: fn(m: *Map($K, $V, $ops), k: K) -> ?*V                 // stale once m grows or is released
pub has         :: fn(m: *Map($K, $V, $ops), k: K) -> bool                // pure
pub remove      :: fn(m: *Map($K, $V, $ops), k: K) -> bool                // true iff k was present
pub clear       :: fn(m: *Map($K, $V, $ops))                              // count becomes 0; keeps the storage
pub keys        :: fn(m: *Map($K, $V, $ops), a: *Allocator) -> ([]K, Error)  // new slice of count(m) keys
pub Iter        :: fn($K: type, $V: type, $ops: KeyOps(K)) -> type       // internal fields
pub Entry       :: fn($K: type, $V: type) -> type                        // struct { pub key: K; pub value: V }
pub iter        :: fn(m: *Map($K, $V, $ops)) -> Iter(K, V, ops)
pub next        :: fn(it: *Iter($K, $V, $ops)) -> ?Entry(K, V)
pub hash_int    :: fn(seed: u64, k: int) -> u64                          // pure
pub hash_u64    :: fn(seed: u64, k: u64) -> u64                          // pure
pub hash_string :: fn(seed: u64, s: string) -> u64                       // pure
pub INT    :: KeyOps(int).{ hash = hash_int, eq = … }                    // eq: ==
pub U64    :: KeyOps(u64).{ hash = hash_u64, eq = … }
pub STRING :: KeyOps(string).{ hash = hash_string, eq = … }
```

- [std.map.keys] Keys are hashed and compared by the ops bundle, a compile-time parameter: two keys are the same key iff `ops.eq` says so, and `ops.hash(seed, k)` must be equal for keys that are the same under every seed (otherwise lookups are unspecified, but memory-safe). Since the bundle is a compile-time value, the map calls its functions directly, and `get`/`has` stay pure when they are. `INT`, `U64` and `STRING` compare with `==`. The map's seed (0 for `init`) is passed to every `hash` call; it lets a program make the slots of its keys unpredictable with a key-dependent hash such as SipHash.
- [std.map.order] The order of the keys returned by `keys`, and of the entries `next` yields, is unspecified but deterministic for a given sequence of operations on a given program and implementation of `std/map`, and the two orders are the same; programs must not depend on it beyond that. `next` yields each key of the map once, with its value, and then `none`; the map must not change while an iterator is used.
- [std.map.hashes] `hash_int`, `hash_u64` and `hash_string` are deterministic functions of their arguments; `hash_string(seed, s)` is 64-bit FNV-1a over the bytes of `s` started from the offset basis `0xcbf29ce484222325 ^ seed`.

### 18.9 [later] Other standard modules

[std.thread.pool] The thread-pool capability is one type: `core.ThreadPool` (the type of `System.threads`, §18.2), re-exported as `thread.Pool :: core.ThreadPool`; §15 writes `*thread.Pool`.

`std/thread` (`Pool`, `Scratch`), `std/atomic` (§15.6), `std/json`, `std/net`, `std/http`, `std/png`, `std/deflate`, `std/font`, `std/ui` (`ui.begin(sys.ui, alloc)` … widgets … `ui.end()`, per-frame arena). See `design.md` §10 and §14.

### 18.10 `std/ast`

The normative interface of code values (§24.3, `code.ast.normative`). Every function is pure (`fn.contract.pure`) and compile-time-only (`ct.only.fn`). `Value` has an internal field (the implementation's value), so a `value` node is made only by `ast.value` and unquotes (`code.quote.convert`); `ast.valid` is false for a `Value` built otherwise. The comment of each `Node` variant gives the production it represents (`code.ast.map`) and, in parentheses, its category or the category of its children where that is not `expr`.

```
// std/ast — code as data (§24)
pub VERSION :: 5

pub UnOp     :: enum { neg; not; bit_not; addr }                                   // - ! ~ &
pub BinOp    :: enum { or; and; eq; ne; lt; le; gt; ge; add; sub; add_wrap; sub_wrap; bit_or; bit_xor;
                       mul; div; rem; mul_wrap; shl; shr; bit_and }
pub AssignOp :: enum { add; sub; mul; div; rem; add_wrap; sub_wrap; mul_wrap; bit_and; bit_or; bit_xor; shl; shr }
pub Category :: enum { absent; list; expr; stmt; decl; part }     // const_decl is decl (also valid as a statement)

pub Node :: union {
    absent
    list:          int                 // number of items (ast.count); ast.at(c, i)
    // leaves (expr)
    ident:         string              // IDENT (its context is not observable)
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
    system                             // #system
    foreign:       Foreign             // #foreign "sym" T
    export_expr:   Foreign             // #export "sym" fn
    insert:        code                // #insert e                   (expr, stmt or decl position)
    macro_call:    MacroCall           // @a.b(args) [block]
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
    unchecked:     code                // #unchecked block
    parallel_stmt: Parallel
    assert_stmt:   Assert
    expr_stmt:     code
    define:        Assign              // left := right   (lists)
    assign:        Assign              // left = right
    op_assign:     OpAssign
    var_decl:      VarDecl             // Name : T [= e]
    or_else:       OrElse              // SimpleStmt OrElse: stmt else [err [, detail]] body, or stmt else return [.variant]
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

pub Value     :: struct { pub type: type; pub text: string; … }    // text: type.name.ct_value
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
pub MacroCall :: struct { pub path: code; pub args: code; pub block: code }   // path: list of ident; block optional
pub If        :: struct { pub bind: code; pub cond: code; pub then: code; pub els: code }  // bind: `if x := e`
pub While     :: struct { pub bind: code; pub cond: code; pub body: code }
pub For       :: struct { pub by_ref: bool; pub first: code; pub second: code
                          pub seq: code; pub end: code; pub body: code }
pub Switch    :: struct { pub operand: code; pub cases: code }
pub Case      :: struct { pub is_else: bool; pub values: code; pub body: code; pub tags: code }  // body: list of statements
pub Labeled   :: struct { pub label: code; pub loop: code }
pub Parallel  :: struct { pub pool: code; pub head: code; pub reductions: code
                          pub worker_clause: code; pub body: code }         // head: a for_stmt without body, or absent (task block)
pub Assert    :: struct { pub is_audit: bool; pub cond: code; pub message: code; pub args: code }
pub Assign    :: struct { pub left: code; pub right: code }
pub OpAssign  :: struct { pub op: AssignOp; pub place: code; pub value: code }
pub OrElse    :: struct { pub stmt: code; pub err: code; pub detail: code; pub body: code
                          pub ret: bool; pub variant: code }   // stmt: a define or assign with one value, or an expr_stmt of a call (syn.else.shape); err, detail: idents or absent (detail only with err); ret: `else return`, whose variant (`.v`) is an ident or absent
pub VarDecl   :: struct { pub name: code; pub type: code; pub init: code }
pub ConstDecl :: struct { pub is_pub: bool; pub tags: code; pub name: code; pub type: code; pub value: code }
pub TestDecl  :: struct { pub name: string; pub param: code; pub body: code }
pub Param     :: struct { pub is_ct: bool; pub variadic: bool; pub name: code; pub type: code }
pub Result    :: struct { pub name: code; pub type: code }
pub Contract  :: struct { pub is_ensures: bool; pub is_audit: bool; pub expr: code }
pub Field     :: struct { pub is_pub: bool; pub tags: code; pub name: code; pub type: code }
pub Member    :: struct { pub tags: code; pub name: code; pub value: code }
pub Variant   :: struct { pub tags: code; pub name: code; pub payload: code }

// inspection and construction
pub node      :: fn(c: code) -> Node
pub make      :: fn(n: Node) -> code                 requires valid(n)
pub valid     :: fn(n: Node) -> bool
pub category  :: fn(c: code) -> Category
pub present   :: fn(c: code) -> bool                 // c is not absent
pub absent    :: fn() -> code
pub equal     :: fn(a: code, b: code) -> bool        // structure and names; not contexts, not positions
pub children  :: fn(c: code) -> code                 // list of every non-absent child node, in source order
// lists
pub count     :: fn(l: code) -> int                  requires category(l) == .list
pub at        :: fn(l: code, i: int) -> code         requires category(l) == .list && 0 <= i && i < count(l)
pub list      :: fn(items: ..code) -> code
pub push      :: fn(l: code, x: code) -> code        requires category(l) == .list
pub concat    :: fn(a: code, b: code) -> code        // a ++ b
// The items of a list are nodes: a list given as an item (to list, push, concat, children) stands for its items.
// names
pub is_name   :: fn(s: string) -> bool               // an IDENT that is not a keyword
pub ident     :: fn(name: string) -> code            requires is_name(name)      // use-site context
pub fresh     :: fn(base: string) -> code            requires is_name(base)      // fresh context
pub name      :: fn(c: code) -> string               requires node(c).ident != none
// values and literals
pub value     :: fn(v: $T) -> code                   // materialisable T, or type (type_ref); string: string_lit
pub int_lit   :: fn(v: u64) -> code
pub float_lit :: fn(digits: string) -> code          // requires a valid FLOAT spelling without '_'
pub char_lit  :: fn(r: rune) -> code
pub string_lit :: fn(s: string) -> code
// text
pub source    :: fn(c: code) -> ?string
pub format    :: fn(c: code) -> string
pub text      :: fn(c: code) -> string               // source(c) if present, else format(c)
pub join      :: fn(parts: ..any) -> string          // each part as fmt.write_any writes it, concatenated
pub doc       :: fn(c: code) -> ?string              // lex.comment.doc of a declaration, field, member or variant
pub SyntaxError :: error "syntax error"
pub ParseDetail :: struct { pub offset: int; pub message: string }   // shown by show
pub Writer     :: core.Writer
pub show       :: fn(w: *Writer, err: Error, d: ParseDetail) -> Error  // "byte OFFSET: MESSAGE"
pub parse_expr :: fn(s: string) -> (code, Error(ParseDetail))
pub parse_list :: fn(s: string) -> (code, Error(ParseDetail))
// positions and failures
pub with_pos  :: fn(c: code, like: code) -> code
pub Failure   :: struct { pub at: code; pub note: string }
// reflection for macros (recorded as inputs of the expansion, §13.5)
pub decl_of     :: fn(t: type) -> code
pub type_tag    :: fn(t: type, $Tag: type) -> ?Tag
pub field_tag   :: fn(t: type, i: int, $Tag: type) -> ?Tag
pub member_tag  :: fn(t: type, i: int, $Tag: type) -> ?Tag
pub variant_tag :: fn(t: type, i: int, $Tag: type) -> ?Tag
```

- [std.ast.categories] **Categories for `valid`.** Expression children (`paren`, `unary.operand`, `binary.*`, `call.callee`, `index.*`, `slice.base`, `select.base`, `deref`, the operands of the type constructors, `run`, `insert`, conditions, values, sequence expressions) must be `expr`. `call.args` is a list of `expr` with an optional last `spread`; `composite.elems` a list of `expr` or of `field_init`. `block`, `case.body` and the bodies of statements are blocks or lists of `stmt` and `decl` (`const_decl` only). `fn_expr.params` and `.results` are lists of `param` and `result`, `.contracts` a list of `contract`. `struct_type` takes a list of `field`, `enum_type.members` of `member`, `union_type` of `variant`; `switch.cases` a list of `case_clause`; the `tags` of a declaration, field, member or variant a list of `expr`. All names (`select.name`, `implicit_sel`, `dollar`, declared names, labels, `macro_call.path` items) are `ident`. `Composite.type`, `Slice.low` and `.high`, `If.bind` and `.els`, `While.bind`, `For.second` and `.end`, `Fn.body`, `VarDecl.type` and `.init`, `ConstDecl.type`, `Result.name`, `Member.value`, `Variant.payload`, `MacroCall.block`, `TestDecl.param`, `Parallel.head`, `.reductions` and `.worker_clause`, `break_stmt` and `continue_stmt`, and `OrElse.err`, `.detail` and `.variant` may be absent (`.detail` only if `.err` is present). `OrElse.stmt` is a `stmt`. With `OrElse.ret`, `.err`, `.detail` and `.body` are absent; without it, `.body` is present and `.variant` absent. A `list` where a single child is expected is invalid.

### 18.11 `std/lint`

The interface of lints (§24.8). Every function is pure and compile-time-only.

```
// std/lint — compile-time lints (§24.8)
ast  :: import "std/ast"
diag :: import "std/diag"

pub Lint :: struct {
    pub run:  fn(v: *View, a: *Allocator, d: *diag.Sink)
    pub deny: bool                                   // reports are errors
}
pub deny     :: fn(l: Lint) -> Lint                  // l with deny = true
pub View     :: struct { … }                         // internal fields; compile-time-only (ct.only.types)

pub module    :: fn(v: *View) -> string              // canonical path of the linted module
pub decls     :: fn(v: *View) -> []code              // the module's items as written (const_decl, test_decl,
                                                     // macro_call, insert) in (display path, position) order;
                                                     // spliced items are only in the invocations' expansions
pub expansion :: fn(v: *View, inv: code) -> code     // the spliced result of an invocation or #insert
pub expr_type :: fn(v: *View, e: code) -> (type, bool)     // checked type of an expression (false: not available)
pub denoted   :: fn(v: *View, t: code) -> (type, bool)     // the type a type expression denotes
pub Target    :: union { absent; local: code; param: code; decl: code; builtin: string; module: string }
pub target    :: fn(v: *View, e: code) -> Target           // what an ident, selection or callee denotes
pub callee    :: fn(v: *View, call: code) -> code          // const_decl of a directly called function, else absent
pub is_builtin_call :: fn(v: *View, call: code) -> bool
pub module_of :: fn(v: *View, d: code) -> string           // canonical path of the module of d
pub value     :: fn(v: *View, e: code) -> code         // the checked compile-time value of e (an ast.Value)
pub tag       :: fn(v: *View, d: code, $T: type) -> ?T   // d: a declaration or a case clause
pub has_tag   :: fn(v: *View, d: code, $T: type) -> bool
pub is_pure   :: fn(v: *View, d: code) -> bool         // §9.8, for a function declaration
pub loc       :: fn(v: *View, c: code) -> diag.Loc     // macro.loc.rule, display path

// standard lints
pub DiscardedError   :: error "an error result is discarded in a test"
pub discarded_errors :: Lint
pub Undocumented     :: error "a pub declaration has no doc comment"
pub documented       :: Lint
pub SwitchElse       :: error "a switch on an enum or union has an else clause"
pub switch_else      :: Lint
pub switch_else_of   :: fn($T: type) -> Lint             // requires: T is an enum or union type
pub IntendedElse     :: struct {}
pub intended_else    :: IntendedElse                     // #tag lint.intended_else exempts an else
```

- [std.lint.view] The queries answer for the checked program, for code values that are views of program text (`code.value.kinds`) — the items of `decls`, their descendants, the results of `expansion`, `callee` and `target` and theirs; for synthetic code they answer `false`, absent or `.absent`. `expr_type` gives the type the checker gave an expression (for an untyped literal expression, the type it takes, `expr.untyped.default`; the literals inside it may have none) and `denoted` the type a type expression denotes; both are `false` where there is none, e.g. for a statement, and in the body of a generic function, of which only the syntax is available. `target` gives the local, parameter, module-scope constant (its `const_decl`), builtin or universe name, or module a name denotes; `callee` the constant declaration of a function called directly (not through a function value; for a generic, the generic declaration). `expansion` gives an invocation's or `#insert`'s spliced code (absent if it spliced nothing, and for an invocation in the body of a generic function, which is expanded per instantiation); spliced code is checked, so it has types. `decls` gives the items written in the module's files only; the declarations a module-scope invocation splices are reached through its `expansion`. `tag` and `has_tag` read the tags of type `T` of a declaration or a case clause (`decl.tag.inert`); `value` gives the compile-time value the checker gave an expression — a constant, a case value, an enum member — as an `ast.Value` node (its type and canonical text, `type.name.ct_value`), absent where there is none or it is not materialisable; `is_pure` is `fn.pure.transitive` for a function declaration, `false` otherwise. Nodes of other modules are reached through `callee` and `target`; every such read is an input of the lint run (`lint.inputs`).
- [std.lint.loc] `loc` gives the location of a node by `macro.loc.rule`, with its display path (`diag.loc.path`); code without a position is located at the `#lint` operand of the run.
- [std.lint.standard] `discarded_errors` reports `DiscardedError` at each `_` that discards an `Error` result (`_ = f()`, `x, _ := g()`) in the module's tests, including tests and statements spliced by invocations; `documented` reports `Undocumented` at the name of each `pub` constant declaration of the module's items that has no doc comment (`lex.comment.doc`).
- [std.lint.switch_else] `switch_else` reports `SwitchElse` at the `else` clause of each `switch` in the module whose operand type (`expr_type`) is an enum or union type, a pointer to a union type, or a `distinct` type of one, including switches spliced by invocations and in function literals and tests, unless the clause has a tag of type `IntendedElse` (`#tag lint.intended_else`, `decl.tag.form`). The message names, in declaration order, the members or variants that no case lists, which are those the `else` covers, or says that it covers none. `switch_else_of(T)` reports the same, for the switches whose operand type is `T` or, for a union `T`, `*T`. Switches in the bodies of generic functions have no operand type (`std.lint.view`) and are not reported.
- *Note:* an `else` turns off `stmt.switch.exhaustive`: a member added later goes to it without an error. `switch_else` surveys such clauses, and `switch_else_of(T)`, after adding a member to `T`, lists the clauses that now take it; both are usually enabled for one run with `--lint-add` (`lint.add`).

### 18.12 `std/prof`

Instrumentation as library macros (§23.9), on the primitives of §13.10, §13.11 and the two runtime intrinsics below.

```
// std/prof — instrumentation (§23.9)
ast :: import "std/ast"

pub Zone    :: struct {}                 // the static registry of zone names (§13.11)
pub Counter :: struct {}                 // the static registry of counter names
pub EmptyName      :: error "an instrumentation name must not be empty"
pub TooManyAmounts :: error "prof.count takes at most one amount"
pub NotLiteral     :: error "prof.zoned needs a function literal with a body"

// macros
pub zone  :: fn(name: string, body: code) -> (code, Error(ast.Failure))         // @prof.zone("n") { … }
pub count :: fn(name: string, amount: ..code) -> (code, Error(ast.Failure))     // @prof.count("n"), @prof.count("n", v)
pub zoned :: fn(name: string, f: code) -> (code, Error(ast.Failure))            // @prof.zoned("n", fn(…) -> … { … })

// primitives, provided by the implementation (pure, fn.pure.instr)
pub EventKind :: enum { begin; end; count }
pub Stamp     :: struct { … }            // internal fields: a reading of the runtime's monotonic clock
pub now       :: fn() -> Stamp
pub record    :: fn(kind: EventKind, id: StaticId, at: Stamp, amount: int)
```

### 18.13 Standard macros

Library macros (§24.4) for code that depends on the structure of a type or on the source text of an argument. Each module-scope macro declares exactly the names written at the invocation (plus hidden helpers, `macro.hyg.hidden`), none of them `pub`, and fails (E0921, at the invocation unless stated) when its type argument is not of the kind it needs. `std/json` is [later] (with the module itself).

```
// std/enums
pub to_string   :: fn($E: type, name: code) -> (code, Error(ast.Failure))   // name :: fn(v: E) -> string
pub from_string :: fn($E: type, name: code) -> (code, Error(ast.Failure))   // name :: fn(s: string) -> ?E
pub NotAnEnum   :: error "the type is not an enum type"
// std/derive
pub eq   :: fn($T: type, name: code) -> (code, Error(ast.Failure))    // name :: fn(a: T, b: T) -> bool
pub hash :: fn($T: type, name: code) -> (code, Error(ast.Failure))    // name :: fn(v: T) -> u64
pub combine :: fn(h: u64, x: u64) -> u64                              // (h ^ x) *% 1099511628211
pub Unsupported :: error "the type has a part without equality or hash"
// std/json [later]
pub derive :: fn($T: type, encode: code, decode: code) -> (code, Error(ast.Failure))
                // encode :: fn(w: *io.Writer, v: T) -> Error;  decode :: fn(p: *json.Parser, v: *T) -> Error
pub Name :: struct { pub name: string }
pub name :: fn(s: string) -> Name                        // #tag json.name("key")
// std/flags
pub derive :: fn($E: type, set: code, bit: code) -> (code, Error(ast.Failure))
                // set :: distinct uN;  bit :: fn(e: E) -> set
pub NotAnEnum      :: error "the type is not an enum type"
pub TooManyMembers :: error "the enum has more than 64 members"
// std/soa
pub derive :: fn($T: type, s: code, make: code, free: code, get: code, set: code) -> (code, Error(ast.Failure))
                // s :: struct { pub len: int; pub F: []FT for each field F: FT of T }
                // make :: fn(a: *Allocator, n: int) -> (s, Error);  free :: fn(a: *Allocator, v: s)
                // get :: fn(v: *s, i: int) -> T;  set :: fn(v: *s, i: int, x: T)
pub NotAStruct :: error "the type is not a struct type with zeroable fields"
// std/check
pub eq       :: fn(a: code, b: code) -> code             // @check.eq(a, b)
pub ne       :: fn(a: code, b: code) -> code             // @check.ne(a, b)
pub near     :: fn(a: code, b: code, tol: code) -> code  // @check.near(a, b, tol)
pub contains :: fn(xs: code, x: code) -> code            // @check.contains(xs, x)
pub is_none  :: fn(x: code) -> code                      // @check.is_none(x)
pub is_some  :: fn(x: code) -> code                      // @check.is_some(x)
pub table    :: fn(f: code, rows: ..code) -> (code, Error(ast.Failure))   // @check.table(f, .{a, b}, …)
pub NotARow  :: error "a row of check.table must be a literal .{…}"
```

- [std.macro.enums] `@enums.to_string(E, name)` declares `name`, which returns the name of its argument's member (an exhaustive `switch`); `@enums.from_string(E, name)` declares `name`, which returns the member with that name, or `none`. `E` must be an enum type (`NotAnEnum` otherwise).
- [std.macro.derive] `@derive.eq(T, name)` declares a pure `name` that is true iff the two values are equal field by field (in declaration order, with `==` for parts whose type supports it, element by element for arrays, field by field for structs, and for optionals both `none` or both present with equal payloads; a `distinct` type as its base type); `@derive.hash(T, name)` declares a pure `name :: fn(seed: u64, v: T) -> u64` (the shape of `map.KeyOps(T).hash`, §18.8) that starts from `14695981039346656037 ^ seed` and combines (`derive.combine`) the hashes of the parts in the same order (`map.hash_string(0, …)` for strings, `map.hash_int(0, …)` for integers other than `u64`, enums, runes and `bool`, `map.hash_u64(0, …)` for `u64`; for an optional 0 when `none`, else 1 and the payload's), so that equal values have equal hashes. A part whose type has neither (slices, unions, functions, `any`; for `hash` also floats, pointers and `Error`) is a failure at the invocation (`Unsupported`).
- [std.macro.json] [later] (with `std/json`) `@json.derive(T, encode, decode)` declares `encode`, which writes a struct value of `T` as one JSON object with the fields in declaration order, each keyed by its name or by the `json.Name` tag of the field, and `decode`, which reads such an object (in any key order; unknown keys are skipped). Internal fields are included exactly when the invocation is in `T`'s module (`macro.hyg.access`).
- [std.macro.flags] `@flags.derive(E, set, bit)` declares `set` as `distinct uN`, the smallest of `u8`, `u16`, `u32`, `u64` with at least one bit per member of `E`, and `bit`, which maps the k-th member (declaration order, from 0) to the value with only bit k set. A type that is not an enum (`NotAnEnum`) and an enum with more than 64 members (`TooManyMembers`) are failures.
- [std.macro.soa] `@soa.derive(T, s, make, free, get, set)` declares the struct-of-arrays type `s` of the struct type `T` (a `pub len` and one `pub` slice per field of `T`, with the field's name) and functions that allocate it for `n` elements (zero values, with `mem.make`; on `OutOfMemory` nothing stays allocated), free it (`mem.free_slice`), and read and write element `i` (`requires 0 <= i && i < v.len`). A type that is not a struct, or has a field that is not zeroable or is named `len`, is a failure (`NotAStruct`). A struct without fields is permitted (`s` then has only `len`).
- [std.macro.check] `@check.eq(a, b)`, `@check.ne(a, b)`, `@check.near(a, b, tol)` and `@check.contains(xs, x)` are statements that evaluate their operands once each, left to right, and trap `assert` unless `a == b`, `a != b`, `abs(a - b) <= tol` (floats) or some element of the slice or array `xs` equals `x`, respectively. The trap is located at the invocation (`macro.loc.rule`) and its message is `check.eq(A, B): VA != VB`, `check.ne(A, B): both are VA`, `check.near(A, B, T): VA and VB differ by more than VT` or `check.contains(XS, X): VX not found`, where A, B, T, XS, X are the operands' text (`ast.text`) and VA, VB, VT, VX their values formatted by `trap.format.values`; its `condition:` line is the canonical text of the generated condition (`trap.report.condition`). An operand `a`, `b`, `tol` or `x` that is an *untyped literal* (an integer, float or character literal, or a unary `-` or `~` or parentheses of one) while the other operand (`b` or `a`; for `tol`, `a`; for `x`, an element of `xs`) is not, has the other operand's type, as in `x == 1`. The operands' types must not be compile-time-only (E0612 at the invocation).
- [std.macro.optional] `@check.is_none(x)` and `@check.is_some(x)` are statements that evaluate the optional `x` once and trap `assert` unless it is `none`, respectively holds a value. The trap is located at the invocation and its message is `check.is_none(X): has value V` or `check.is_some(X): is none`, where X is the operand's source text (`ast.text`) and V the value, formatted as `trap.format.values` says. (`none` is a keyword, so neither can be named `check.none`.)
- [std.macro.table] `@check.table(f, R1, …, Rn)` is the statements `f(E1); …; f(En)`, where `Ei` are the elements of the composite literal `Ri` (written `.{…}`, without a type and without element names); each call is located at its row (`ast.with_pos`). When `f` is a call `g(A1, …, Ak)`, the statements are `g(A1, …, Ak, Ei)` instead: the call's arguments come before each row's elements (and are evaluated once per row). A row that is not such a literal (`P.{1, 2}`, `.{a = 1}`) is a failure (`check.NotARow`, E0921 at the row).

## 19. Tests

```
test "push then pop" (sys: *System) {
    …
}
test "divmod" {
    q, r := divmod(7, 2)
    assert(q == 3 && r == 1)
}
```

- [test.decl.form] `test STRING [ "(" [ name: *System ] ")" ] Block` at module scope. [test.decl.param] The parameter, if present, must have type `*System` (E0005 at the parameter). [test.decl.unique] Test names are unique within a module (E0004 at the second test's name). Tests are not callable and not exported.
- [test.decl.selected] The **selected** tests of a build are those of the root module and, with `--all` (`w test`, `w build --test`), those of every project module (`mod.package`). Only the declarations of selected tests are checked (their headers and bodies are units, §0.4, with E0004 and E0005 among their rules); the test declarations of every other module, in particular of `std`, are parsed (their lexical and syntax errors are reported, §0.4) but not checked, and contribute nothing to the program. So importing a module never costs the checking of its tests.
- [test.run.select] `w test <dir|file.w>` builds the program with tests enabled (test build mode, §20) and runs every test of the root module in source order (files in sorted order); with `--all`, of every project module, modules in canonical-path order.
- [test.run.isolated] A trapping test fails without stopping the run; the next test runs with a fresh frame region and call stack. (An implementation may run each test in a child process.)
- [test.run.pass] A test **passes** if it returns without trapping and, when it took `sys`, without leaking.
- [test.system] The test `System` has the real `fs`, `clock` and `process` (tests should use temporary paths), a `random` whose bytes are the outputs of splitmix64 started at 0 (each 64-bit output little-endian), restarted for each test, empty `args`, `stdout`/`stderr` captured per test, and a leak-checking `alloc` without `resize` (`core.cap.optional`): any allocation made through it and not freed when the test returns fails the test. It also traps `bad free` like the runtime allocator (`core.alloc.runtime`).
- [test.output.format] **Output** (to standard output), for each test in order:
  - the line `test "NAME" ... ok` if it passed, or `test "NAME" ... FAIL` if it failed (NAME as written in the source, escapes decoded);
  - after a `FAIL` caused by a trap: the trap report (§17.2), with `<function>` being `test "NAME"` for a location in the test body;
  - after a `FAIL` caused by leaks: `leak: N allocations were not freed` (`1 allocation was not freed` for N = 1), then for each leaked block in allocation order `  SIZE bytes allocated at PATH:LINE:COL in FUNCTION`, where SIZE is the `size` argument of the `alloc` call that returned the block (in decimal; not rounded up, and without the header), the location is the innermost call site in the call chain of the allocation that is outside `std` (the first token of that call expression), and FUNCTION is the display name of the function containing it;
  - after a `FAIL`, if the test wrote to its captured `stdout` or `stderr`: the line `--- output`, the captured bytes of both writers in the order they were written, a line feed if they did not end with one, and the line `---`. (Output of passing tests is not shown.)
  Then the line `P passed, F failed`.
- [test.leak.trap] A test that traps is not leak-checked: no leak lines follow its trap report, whatever it allocated.
- [test.exit] `w test` exits with status 0 if every test passed and 1 otherwise.
- [later] `requires` clauses drive property-based testing (generated inputs filtered by preconditions; `ensures` as the oracle).

## 20. Build modes and the driver

### 20.1 Build modes

| Mode | Command | `audit` | Other checks |
|---|---|---|---|
| debug (default) | `w build <dir>` | on | on |
| release | `w build --release <dir>` | off | on |
| test | `w test <dir>` | on | on |

- [build.mode.checks] All checks of §17 are on in every mode; only `#unchecked` removes implicit checks, locally.
- [build.mode.audit] `--audit=on|off` overrides the audit default of the mode.
- [build.mode.same_behaviour] Apart from audits and instrumentation (§23), the mode does not change observable behaviour.

### 20.2 Driver commands

[build.driver.commands] A conforming implementation provides at least these commands. `<prog>` is a directory (the project directory and root module) or a single `.w` file (`mod.root.file`).

| Command | Meaning | Exit status |
|---|---|---|
| `w check [flags] <prog>` | load, parse and check the program | 0 if valid, 1 if not |
| `w run [flags] <prog> [args…]` | check, then run `main` (in an interpreter or by building and executing it) with `args` as program arguments | 1 on a compile error; otherwise `main`'s result, or 134 after a trap |
| `w test [flags] <prog>` | check (without requiring `main`), then run the tests (§19) | 1 on a compile error or a failed test; 0 otherwise |
| `w build [flags] <prog>` | check and produce an executable (or, with `--target=c`, a C file) | 0 / 1 |

[build.driver.flags] Flags:

| Flag | Meaning |
|---|---|
| `--help` | write a description of the commands to standard output and exit (`build.driver.help`) |
| `--diag-format=codes\|human` | diagnostic output format (§0.4) |
| `--release` | release mode (audits off) |
| `--audit=on\|off` | override the audit default |
| `--ct-steps=N` | step limit of each compile-time evaluation (`limit.ct.steps`) |
| `--lib` | (`check`) do not require `main` |
| `--all` | (`test`, `build`) select the tests of every project module (`test.decl.selected`) |
| `--test` | (`build`) build the program's selected tests instead of `main` (`build.driver.test`) |
| `--target=c\|linux-aarch64\|linux-x86_64` | (`build`) target; every implementation supports `c`; `linux-aarch64` is optional (`mem.target.native_foreign`) [later: `linux-x86_64`] |
| `-o PATH` | (`build`) output file |
| `--instrument=off\|zones\|functions` | instrumentation (§23.4); default `off`; `functions` is [later] |
| `--error-trace=on\|off` | (`run`, `test`, `build`) keep the error-return trace at run time (default `on`) or not (`err.trace.off`) |
| `--trace-out=PATH` | where to write the trace (§23.6) |
| `--profile-summary=PATH` | where to write the deterministic profile summary (§23.6) |
| `--profile=sample` | [later] sampling profiler (§23.5) |
| `--profile-compiler=PATH` | [later] trace of the compiler itself (§23.8) |
| `--profile-compiler-summary=PATH` | [later] deterministic summary of the compiler's macro expansions and lint runs (§23.8) |
| `--instrument-only=PREFIX[,PREFIX…]` | [later] restrict `--instrument=functions` to functions whose display names begin with a PREFIX (§23.4) |
| `--lint=on\|off\|deny` | (`check`, `build`, `run`, `test`) run lints (default `on`), run none, or make every lint diagnostic an error (§24.8) |
| `--lint-add=EXPR` | (`check`, `build`, `run`, `test`) also enable the lint that the W expression `EXPR` gives, for every module of the project, for this run (`lint.add`); an empty `EXPR` is a usage error |

- [build.driver.help] `w --help`, and `--help` among the flags of a command (`w build --help`), writes a description of the commands and flags to standard output (its text is implementation-defined), does nothing else (no `<prog>` is needed; the arguments after `--help` are not read) and exits with status 0. A usage error in a flag before it is still a usage error (`build.driver.usage`), which may write the same description to standard error.
- [build.driver.flag_order] Flags precede `<prog>`; everything after `<prog>` for `w run` is passed to the program. Flags may be given as `--name=value` or `--name value`.
- [build.driver.trailing] For `w check`, `w test` and `w build` nothing may follow `<prog>`: an argument after it, a flag included, is a usage error.
- [build.driver.flag_command] A flag whose meaning above names commands in parentheses applies only to those; given to another command it is a usage error (`w check --target=c p.w`, `w run --lib p.w`). The other flags apply to every command.
- [build.driver.flag_once] Each flag may be given at most once; a repeated flag is a usage error, even with the same value.
- [build.driver.prog] `<prog>` must be a `.w` file that can be read or a directory that contains at least one `.w` file (`mod.dir.files`); any other path (missing, empty of `.w` files, another kind of file, unreadable) is a usage error. Errors in the modules it imports are diagnostics (E0319).
- [build.driver.usage] A command line the driver does not accept — an unknown command or flag, a flag that takes a value given none or an invalid one (`--audit=maybe`, `--ct-steps=x`), a value given to a flag that takes none (`--release=1`), a missing `<prog>`, and the cases of `build.driver.trailing`, `build.driver.flag_command`, `build.driver.flag_once` and `build.driver.prog` — is a **usage error**: the driver writes a message to standard error (no diagnostic code, not even in `--diag-format=codes`), does nothing else, and exits with status 2.
- [build.driver.test] `w build --test [--all] <prog>` checks the program as `w test` does (no `main` is needed, the selected tests are checked, `test.decl.selected`) and produces an executable, or with `--target=c` a C file, that runs the selected tests as `w test` does when executed with no arguments: it writes the output of `test.output.format` to standard output and exits with the status of `test.exit`.
- [build.driver.target_default] `--target=c` is supported by every implementation: `w build` then writes the program as one C file (`ctarget.c89`, at the `-o` path; without `-o` at an implementation-defined path) and runs no other program. Without `--target`, `w build` produces an executable for the host if the implementation can (e.g. by running a C compiler on that C file); an implementation that cannot produce executables treats `w build` without `--target` as a usage error (`build.driver.usage`).
- [build.driver.run_foreign] When `w run` executes the program in an interpreter, it may support calls to only an implementation-defined set of `#foreign` functions; calling any other `#foreign` function at run time traps with an implementation-defined kind (e.g. `unsupported`). The program is still accepted, and `w build` must build it.
- [build.driver.stdout] For `w run`, the program's standard output and error are the driver's; compile diagnostics go to standard error before the program runs.
- [later] A build program `build.w` in the project root, run at compile time with a compiler API, configures packages, targets, build options (§13.10), project-wide lints (§24.8) and generated code (`design.md` §15).

## 21. [later] features

The features tagged [later] are specified but not yet implemented by the reference compiler; an implementation may leave them out (`conf.impl.later`).

## 22. Examples

The examples are in [the tutorial](tutorial/README.md).

## 23. Instrumentation and profiling

Profiling and instrumentation are meant to be easy and cheap: explicit zones and counters cost nothing when disabled and a few instructions when enabled, function-level and sampling profiles need no source changes, and the output opens in standard trace viewers.

Zones and counters are library macros of `std/prof` (`@prof.zone`, `@prof.count`, `@prof.zoned`, §23.9, §18.12), built on primitives no macro can express: a build-option query (§13.10), static registries (§13.11) and two runtime intrinsics. The runtime owns the per-thread buffers, pairs the events into zones, closes the zones open at a trap and writes the output (§23.6). (The statements `#zone` and `#count` of earlier versions are no longer part of the language, `lex.directive.known`.)

### 23.1 Principles

- [instr.buffer.runtime] Instrumentation records go to a **per-thread buffer owned by the runtime**, like the panic path (§17.2). The program cannot read it: it is write-only for the program and is not reachable through any capability.
- [instr.effect.none] Recording is **not an observable effect** (§7.12): it never constrains optimisation, inlining or trap motion (§7.13), and it does not make a function impure (`fn.pure.instr`), so instrumented code may be used in contracts' callees, parallel regions and compile-time evaluation.
- [instr.off.nothing] When instrumentation is off (the default), `@prof.zone(N) { B }` executes exactly as the block `B`, and `@prof.count` does nothing (its amount is checked but not evaluated). The program's observable behaviour is the same with instrumentation on or off, provided no counter's amount traps (`instr.count.value`).
- [instr.ordering] Timestamps are read from a monotonic clock owned by the runtime. Because instrumentation does not constrain optimisation, the work attributed to a zone may move slightly across its boundaries; the counts of §23.6 are exact.

### 23.2 Zones

- [instr.zone.scope] When enabled, executing `@prof.zone(N) { B }` records a **zone** named `N` on the current thread: it begins when control enters `B` and ends when control leaves `B` by any path — falling off the end, `break`, `continue` or `return` — after the defers of `B` have run (the zone ends on every exit path, as if by a `defer` registered first in `B`).
- [instr.zone.tree] Zones on one thread nest: a zone begun while another is open (in the same function or in a callee) is its child. Zones with the same name are aggregated by name in the summary.
- [instr.zone.block] `B` is an ordinary block for scoping, `defer`, `break`/`continue` and terminating-statement analysis (`stmt.term.def`).
- [instr.zone.trap] When a trap occurs, every open zone of every thread is closed at the time of the trap and the buffers are written out after the trap report (`trap.path.report`, §23.6); the exit status is unchanged.

### 23.3 Counters

- [instr.count.value] The amount of `@prof.count(N, v)` (default 1) has expected type `int` (E0450). It must be pure (`fn.contract.pure`; E0602–E0604). It is evaluated only when instrumentation is enabled; a trap during its evaluation is an ordinary trap.
- [instr.count.record] When enabled, executing `@prof.count(N, v)` adds `v` to the counter `N` of the current thread and records an event with the current time and the counter's new value.

### 23.4 Enabling instrumentation

- [instr.flag.instrument] `--instrument=off|zones|functions` (on `w run`, `w test`, `w build`) selects what is recorded: `off` (default): nothing; `zones`: the zones and counters of `std/prof` (the events of `prof.record`, §23.9); `functions` [later]: additionally an automatic zone for every function invocation, named by the function's display name (§9.9), covering the whole invocation from entry (before `requires`) to exit (after `ensures`), recorded even for inlined calls. [later] `--instrument-only=PREFIX[,PREFIX…]` restricts the automatic zones to functions whose display names begin with one of the prefixes (`--instrument-only=main.parse,std/json`).
- [instr.flag.build] For `w build`, instrumentation is fixed at build time: an executable built with `--instrument=off` contains no instrumentation code at all.
- [instr.ct] Zones and counts executed during compile-time evaluation (§13) record into the compiler's own profile when compiler profiling is enabled (§23.8), and otherwise do nothing; they never affect the result of the evaluation.
- [instr.threads] Each thread (the main thread and every pool worker, §15) has its own buffer; zones of a parallel region belong to the worker thread that ran them.

### 23.5 Sampling profiler [later]

- [instr.sample.mechanism] `--profile=sample[:HZ]` (default 1000 Hz) builds or runs the program with a sampling profiler in the runtime: a per-thread timer signal interrupts the program, and the handler walks the frame-pointer chain (`mem.target.frame_pointers`) and appends the program counters to the thread's buffer. No other code is changed, so the profiled program runs the same code as the unprofiled one.
- [instr.sample.symbols] Samples are symbolised with the program's line table into display names and source locations when the output is written.
- [instr.sample.c] On the `c` target the profiler uses POSIX `setitimer`/`SIGPROF` where available and is otherwise unavailable (the flag is then an error of the driver).

### 23.6 Output

- [instr.out.when] Instrumentation output is written when the program ends: after `main` returns (`entry.main.exit_flush`), after a trap (after the report, `trap.path.report`), or after `w test` has run all tests.
- [instr.out.trace] `--trace-out=PATH` writes a trace in the Chrome trace-event JSON format (readable by Perfetto and `chrome://tracing`) to `PATH`. If instrumentation is enabled and neither `--trace-out` nor `--profile-summary` is given, the trace is written to `w-trace.json` in the current directory. The file is one JSON object with a `traceEvents` array containing: for each zone a complete event `{"name": N, "ph": "X", "ts": BEGIN_US, "dur": DUR_US, "pid": 1, "tid": THREAD}`; for each count event a counter event `{"name": N, "ph": "C", "ts": TS_US, "pid": 1, "tid": THREAD, "args": {"value": TOTAL}}`; and a thread-name metadata event per thread (`main` for the main thread, `worker K` for pool worker K). Times are microseconds (fractional) from the start of the run; zones closed by a trap carry `"args": {"trap": true}`. The order of events and any additional fields are implementation-defined.
- [instr.out.summary] `--profile-summary=PATH` (`-` for standard error) writes a **deterministic summary**: one line per zone name, `zone NAME N` where `N` is the number of times a zone of that name ended, and one line per counter name, `count NAME TOTAL`, the sum over all threads of the amounts added; lines sorted byte-wise, each ending in LF. Names are written verbatim. The summary contains no timings, so it is identical across runs, backends and thread counts, and conformance tests use it.
- [instr.out.unobservable] Both outputs are produced by the runtime outside the program's observable behaviour (§7.12): a failure to write them does not change the program's exit status.

### 23.7 Allocation profiling [later]

- [instr.alloc.library] Allocation profiling needs no language support: allocators are injected (§6, §18.3), so a profiling allocator wraps another. `mem.profiling(parent) -> Profiling` and `mem.profiling_allocator(p: *Profiling) -> Allocator` (§18.4) forward to the parent and record, with `@prof.count`, the counters `alloc.count`, `alloc.bytes`, `free.count` and `free.bytes`; when the sampling profiler is enabled they also record the call stack of each allocation.

### 23.8 Profiling the compiler [later]

- [instr.compiler.profile] `w build --profile-compiler=PATH` (also on `w check`, `w run`, `w test`) writes a trace of the compiler itself in the format of `instr.out.trace`: one zone per phase (loading, lexing and parsing per file, checking per unit, lowering, code generation per function), one zone per compile-time evaluation (named by its display path and position) and per generic instantiation (named by the instantiation's display name, §9.9), and the zones and counts executed by compile-time code (`instr.ct`). It also has one zone per macro expansion (§24.4), named `expand`, a space, the callee's display name, a space and the invocation's location `PATH:LINE:COL`, and one zone per lint run (§24.8), named `lint`, a space, the canonical name of the `Lint` constant, a space and the module's canonical path; and the counters `macro.nodes` (nodes spliced), `macro.memo_hits` (expansions reused within the build) and `lint.reports`.
- [instr.compiler.summary] `--profile-compiler-summary=PATH` writes a deterministic summary of the compiler's own work: one line `expand NAME COUNT NODES` per macro (its display name, the number of its expansions in the build and the total nodes they spliced) and one line `lint NAME MODULE REPORTS` per lint run, each ending in LF, sorted byte-wise.

### 23.9 Instrumentation in `std/prof`

```
prof :: import "std/prof"

parse :: fn(src: string) -> int {
    @prof.zone("parse") {
        @prof.count("parse.bytes", len(src))
        …
    }
    return 0
}

lex :: @prof.zoned("lex", fn(src: string) -> int { … })
```

- [instr.prof.zone] `@prof.zone(N) { B }`, with a trailing block argument (§24.4), records the zone `N` around `B` (§23.2, `instr.zone.scope`, `instr.zone.tree`, `instr.zone.block`, `instr.zone.trap`; with `build_option("instrument")` `"off"`, `instr.off.nothing`). `N` must be a comptime-known `string` (E0486, E0450 at the argument) and not empty (`EmptyName`, E0921 at the invocation). The zone is recorded under the key `N` of the registry `prof.Zone` (§13.11).
- [instr.prof.count] `@prof.count(N)` and `@prof.count(N, v)` add 1, respectively `v`, to the counter `N` (§23.3, `instr.count.value`, `instr.count.record`), with the name rules of `instr.prof.zone` and the registry `prof.Counter`. The amount `v` has expected type `int` (E0450 in `v`) and must be pure (E0602–E0604 in `v`); it is checked in every build and evaluated only when instrumentation is enabled. More than one amount is a failure (`TooManyAmounts`, E0921 at the invocation).
- [instr.prof.zoned] `@prof.zoned(N, f)`, where `f` is a function literal with a body, is that function literal with its body enclosed in a zone `N` as by `instr.prof.zone`; its contracts stay outside the zone. Any other `f` is a failure (`NotLiteral`, E0921 at `f`). An invocation that is the whole value of a constant declares the function, as the literal would (`f :: @prof.zoned("f", fn …)` is named `main.f`, `fn.name.display`).
- [instr.prim.record] `prof.record(kind, id, at, amount)` appends an event to the runtime-owned buffer of the current thread (`instr.buffer.runtime`): the beginning (`.begin`) or end (`.end`) of a zone, or the addition of `amount` to a counter (`.count`), named `static_key(id)`, at the time `at`. When instrumentation is disabled it does nothing. `prof.now()` reads the runtime's monotonic clock (`instr.ordering`). Neither is an observable effect (`instr.effect.none`) nor makes a function impure (`fn.pure.instr`); a `Stamp`'s contents are internal to `std/prof` and are not observable behaviour.
- [instr.prim.runtime] The runtime pairs the `.begin` and `.end` events of each thread into zones (an `.end` ends the innermost open zone), closes the zones still open at a trap (`instr.zone.trap`) and writes the output of §23.6, naming events by the keys of their ids. During a compile-time evaluation, `prof.record` records into the compiler's profile when compiler profiling is enabled (`instr.ct`).
- *Note:* `std/prof`'s macros read `build_option("instrument")`: with `"off"`, `@prof.zone(N) { B }` expands to `{ B }` and `@prof.count` to code that checks the amount without evaluating it (an `assert` of it inside `if false`, which also enforces purity); otherwise the zone expands to a block that records `.begin`, registers the `.end` as its first `defer`, and then contains `B`. Generated code is ordinary code, so the costs of `instr.off.nothing` and `instr.flag.build` are those of the expansions.

## 24. Code as data

Macros compute syntax as ordinary compile-time W code. `code` values are immutable syntax trees, built with quotes and `std/ast` (§18.10) and decoded one level at a time into the plain union `ast.Node`; a **macro** is an ordinary module-scope function that returns `code`, invoked with the marked syntax `@m(args)`; its result is spliced in place of the invocation and checked there, with hygienic names. **Tags** attach inert compile-time values to declarations (§6.6), and **lints** are W functions that read the checked program and report diagnostics (§24.8). Nothing here changes existing code silently: every expansion is visible at its invocation, and a program that uses none of `@`, `#insert`, `#quote`, `#tag` and `#lint` is compiled as before.

Invocations and `#insert` are in expression, statement and module-scope position (§24.6 `macro.phase.module`), and lints (§24.8) run.

```
check :: import "std/check"
enums :: import "std/enums"

Color :: enum { red; green; blue }
@enums.to_string(Color, color_name)            // module scope: declares color_name :: fn(v: Color) -> string

test "names" {
    @check.eq(color_name(.green), "green")     // statement position
}
```

*Note:* the rationale and the rejected alternatives are in design.md §8a, which also lists where this section resolved the original design record (decision 63).

### 24.1 Code values

- [code.type.def] `code` is a predeclared type of the universe. Its values denote syntax trees, lists of syntax trees, or nothing (the **absent** code, its zero value). `code` is zeroable. It has no operators (E0446); `ast.equal` compares trees.
- [code.type.ct_only] `code` is compile-time-only (`ct.only.types`). Using a `code` value at run time is an error (E0485, located as for `type.type.no_runtime`). A `$` parameter of type `code` is an error (E0813 at the type). A constant of type `code` is permitted (`Q :: #quote(a + 1)`); `decl.const.no_refs` does not apply to it.
- [code.value.immutable] Code values are immutable; operations that build code return new values. Whether two values share storage is not observable.
- [code.value.kinds] A code value is a **view of program text** (any node of a loaded file: a macro argument, the result of `ast.decl_of`, a node of a lint view), a **synthetic node** (made by a quote, `ast.make` or another constructor of §18.10), or a **list** (`ast.list`, `ast.push`, `ast.concat`, list children). The code of program text is given by the mapping of `code.ast.map`.

### 24.2 Quotes

```
q1 := #quote(a + f(b))                      // an expression
q2 := #quote { x := 1; y := x * 2 }         // a list of statements
q3 := #quote { pub $(name) :: fn(v: $(T)) -> string { switch v { $(..cases) } } }   // declarations
q4 := #quote { case .$(m): return $(m) }    // case clauses
```

- [code.quote.expr] `#quote(E)` evaluates to the code of the expression `E`.
- [code.quote.list] `#quote { L }` evaluates to a list whose items are the codes of the items of `L`, in order. Items are statements, declarations (`pub` constants, tests, constants with tags) and case clauses; a `#tag` item is folded into the item it applies to (its `tags`).
- [code.quote.syntax] The quoted text is not checked: its names are not looked up and its types not computed when the quote is written or evaluated. Only the operands of its unquotes are checked, as expressions of the enclosing function. Identifiers of a quote that are not produced by an unquote have *quote context* (`macro.hyg.context`).
- [code.quote.eval] Evaluating a quote evaluates its unquote operands once each, left to right in source order, and builds the tree. A quote in a generic function or type function is evaluated per instantiation, like any expression.
- [code.quote.convert] An unquote `$(e)` is replaced by a code value determined by the type of `e` and the unquote's position:

  | `e` has type | in an expression or type position (`Operand`) | in a name position (`Name`) | in a string position (`Str`) |
  |---|---|---|---|
  | `code` | that code | that code, which must be an `ident` | that code, which must be a `string_lit` |
  | `string` | a `string_lit` node | an identifier with use-site context (`ast.ident`) | that string |
  | `type` | a `type_ref` node | — | — |
  | any other materialisable type (§13.3) | `ast.value(e)` | — | — |

  An operand of a type the table does not allow for the position is an error (E0924 at `e`). A code value of a category the position does not accept (`std.ast.categories`), or a string that is not a name (`ast.is_name`) in a name position, traps (`requires`) when the quote is evaluated.
- [code.quote.splice] A list splice `$(..e)` requires `e` of type `[]code` or a list `code` (E0924 at `e`) and is replaced by its items, in order; each item must suit the list (a `requires` trap otherwise). In the cases of a `switch`, the items are case clauses.

### 24.3 The `std/ast` library

- [code.ast.normative] `std/ast` (§18.10) is part of this specification: its `Node` union, its auxiliary types and the behaviour of its functions are normative. `ast.VERSION` is the version of the node set. Adding a construct to the grammar adds variants and increments it; existing variants keep their meaning, except that removing a construct from the language (as `#zone` and `#count` were, `VERSION` 2) removes its variants and increments it too. `VERSION` 3 added `OrElse` (§8.12), `VERSION` 4 its `ret` and `variant` (`else return`), and `VERSION` 5 the `tags` of `Case` (tags on case clauses, §6.6). *Note:* macros should give their `switch`es on `Node` an `else`.
- [code.ast.map] The code of program text is given by the mapping from the productions of §3 to `Node` variants (the comments of §18.10). Parentheses are kept as `paren`. Automatic semicolons, the parentheses of a one-result `Results` list and the spelling of literals are not represented (`int_lit` holds the value, `float_lit` the digits without `_`, `string_lit` the decoded value, `char_lit` the rune). A statement that is an expression is an `expr_stmt`; a trailing block argument is the `block` of its `macro_call`.
- [code.ast.roundtrip] For every `Node` `n` with `ast.valid(n)`, `ast.node(ast.make(n))` equals `n` (children compared by `ast.equal`).
- [code.ast.pure] Every `std/ast` function is pure (`fn.contract.pure`) and compile-time-only. Their allocations (of nodes, lists and strings) are not allocations of the evaluation's heap (`limit.ct.heap_what`) and are not observable.
- [code.ast.valid] `ast.valid(n)` holds if and only if every child has the category `std.ast.categories` requires (`absent` only where it is optional there); every `ident` name satisfies `ast.is_name` (an IDENT that is not a keyword; `_` is one, in any position: where `_` may stand is checked when the code is, as for program text); and the restrictions `syn.simple.shape`, `syn.else.shape`, `syn.cond.ident`, `syn.expr.elem_named` and `syn.results.all_or_none` hold. `ast.make` requires it.
- [code.ast.source] `ast.source(c)` is the program text of `c`, from the first byte of its first token to the last byte of its last token, if `c` is a view of program text (`code.value.kinds`), and `none` otherwise.
- [code.ast.format] `ast.format(c)` is the **canonical text** of `c`, on one line: the tokens of `c`, in grammar order, each spelled canonically, separated by one space, except that:
  - there is no space after `(` `[` `.{` `.` `$` `@`, a prefix operator or a type prefix (`*` `?` `[]` `[N]`), or the `..` of a spread, a variadic parameter, a slice or a range;
  - there is no space before the `(` of a call, an invocation, `fn`, `assert` or `audit`, the `[` of an index or slice, `)` `]` `,` `;` `.*` `.{`, the `.` of a selection, the `..` of a slice or a range, and the `:` of a field, parameter, result, variant, case or label;
  - a block, a body and the braces of a `struct`, `enum`, `union` or `switch` are `{ I1; I2 }` (items separated by `;`), empty ones `{}`; a list literal is `.{a, b}`; a list code is its items separated by `, ` (expressions) or `; `;
  - each tag of a declaration, field, member or variant is written as an item `#tag E;` before it, in order (`#tag 1; X :: struct { #tag 2; f: int }`);
  - integers are decimal, floats as stored, characters and strings as in `type.name.ct_value`; a `type_ref` is its type's canonical name and a `value` node the canonical form of its value (`type.name.ct_value`);
  - the operand of a `binary` that has lower precedence (on the right: lower or equal precedence) than the operator, a `binary` operand of a `unary`, and a `unary` or `binary` base of a call, index, slice, selection, dereference or literal, is written in parentheses when it is not a `paren` node.

  For codes without `type_ref` and `value` nodes, `ast.parse_expr` or `ast.parse_list` of the canonical text gives an equal tree.
- [code.ast.parse] `ast.parse_expr(s)` and `ast.parse_list(s)` parse `s` as an `Expr`, respectively a `QuoteList`, under §2–§3 (as a file that consists of `s`). On failure they return `ast.SyntaxError` with the detail `ParseDetail.{offset, message}` (`offset` a byte offset into `s`; the message is not normative), which `ast.show` writes as `byte OFFSET: MESSAGE`; this is not a compile error. The identifiers of the result have use-site context.
- [code.ast.positions] No `std/ast` function reveals a source position. `ast.with_pos(c, like)` is `c` with `like`'s position (`macro.loc.rule`): the position of `like`'s first token (none if `like` is absent, an empty list or has no position). For a list `c` it is the list of `c`'s items, each with that position.
- [code.ast.decl_of] `ast.decl_of(T)` is the code of the constant declaration whose initialiser created the nominal type `T` (for a type created by a type-function instantiation, `generic.typefn.created`, the type function's declaration), or absent for other types.
- [code.ast.tags] `ast.type_tag(T, Tag)` reads the tags (`decl.tag.inert`) of the declaration `ast.decl_of(T)`; `ast.field_tag(T, i, Tag)`, `ast.member_tag(T, i, Tag)` and `ast.variant_tag(T, i, Tag)` those of the i-th field, member or variant of `T` (`requires` as for `field_info`, `member_info`, `variant_info`). `ast.doc(c)` is the doc comment (`lex.comment.doc`) of a declaration, field, member or variant of program text, and `none` otherwise.

### 24.4 Splicing and invocations

```
@check.eq(sum(xs), 6)                       // statement position: expands to statements
err := @fmtx.print(sys.stdout, "x = {x}\n") // expression position (a user macro): expands to an expression
@json.derive(Point, write_point, read_point) // module scope: expands to declarations
@prof.zone("parse") { parse_all(p) }        // statement position, with a trailing block argument
#insert TABLE_DECLS                          // splices an existing code value
```

- [macro.insert.operand] `#insert e` evaluates `e` at compile time as one evaluation (§13.5; E0901–E0903 at `e`). `e` must have type `code` (E0911 at `e`), or be a call of a function whose results are `(code, Error(D))`; for the latter, `macro.fail.report` applies.
- [macro.call.callee] In a macro invocation `@P(args)`, `P` must denote a module-scope constant whose value is a function declared at module scope (its own initialiser, or another such constant: `alias :: m` makes `@alias` invoke `m`), whose results are `code` or `(code, Error(D))` (E0920 at the last name of `P`; a local constant, even of a module-scope function, is not one). The usual rules for names (§6, §11.4) apply to `P`.
- [macro.call.args] Arguments correspond to parameters as in a call (§7.6; E0460, E0461; a spread is E0481 at the `..`). For a parameter of type `code`, the argument is neither checked nor evaluated: the parameter receives the argument's code (`code.value.kinds`). For a variadic parameter `..code`, the parameter receives the codes of the remaining arguments, in order. Every other argument is checked with the parameter's type as its expected type (for `$` parameters, by §12.2) and evaluated at compile time; it must be comptime-known (E0486) unless it is or contains `#system` (`ct.system.where`).
- [macro.call.block] An invocation followed by a block (`ExprList Block`, `syn.simple.shape`, in statement position only) has the block as an additional last argument: the code of that `Block`, whose parameter must have type `code` or `..code` (E0925 at the `{`).
- [macro.call.meaning] The invocation is one compile-time evaluation of the call of `P` with those arguments (E0901–E0903 at the invocation's `@`; `limit.ct.steps` and `limit.ct.heap` apply to it). Its result is spliced by `macro.splice.category`.
- [macro.fail.report] If the error result of the call is not `ok`, the expansion fails: E0921, located by `macro.loc.rule` at the detail's `at` when the detail type is `ast.Failure` and `at` is present (so at the invocation when `at` is in another file), and at the invocation otherwise. Nothing is spliced. *Note:* a macro's `requires` clauses are for misuse by the macro's author (a violation is E0901 at the invocation); user errors should be failures with an `at`, for a good location.
- [macro.splice.category] The result, or the value of an `#insert` operand, must suit the position (E0922 at the invocation):
  - in an `Operand` position (including type positions) it must be an expression;
  - in statement position (the entire expression of an expression statement) it may be absent (nothing is spliced), an expression (an expression statement; `stmt.expr.call` applies), a statement, or a list of statements and local constant declarations; a list's items replace the statement in its statement list, in order, and no scope is opened;
  - at module scope (an `InsertDecl` or a `MacroCall` item) it may be absent, a declaration (`const_decl`, `test_decl`, `insert`, `macro_call`), or a list of declarations.
- [macro.splice.check] The spliced code is checked as if it were written in place of the invocation, with its identifiers resolved by §24.5. The restrictions of §3 that `ast.valid` does not cover apply to it, with their codes, located by `macro.loc.rule`; they are errors of the invocation's unit, not syntax errors of a file (`diag.report.syntax_first` does not apply to them).
- [macro.splice.once] Each invocation and `#insert` is expanded as if exactly once per build, and once per instantiation when it occurs in the body of a generic function or type function (`ct.once`). An invocation in spliced code is one per occurrence: if a macro splices an argument that contains an invocation twice (`$(e) + $(e)`), each copy is an invocation of its own and is expanded. Expansions are isolated and deterministic (`ct.isolated`, `ct.deterministic`); the meaning of a program does not depend on the order in which they are performed.
- [macro.splice.nested] A spliced result may contain further invocations and `#insert`s; they are expanded in turn. Their nesting is bounded (`limit.macro.depth`, E0990 at the invocation that exceeds it), and so is the number of nodes in one result (`limit.macro.nodes`, E0991 at the invocation).

### 24.5 Hygiene

- [macro.hyg.context] Every identifier in a code value has a **context**:
  - *use-site*: identifiers of program text, and identifiers made by `ast.ident`, by an unquote of a `string` in a name position, or by `ast.parse_expr` and `ast.parse_list`;
  - *quote context (M)*: identifiers written in a `#quote` in module M;
  - *fresh*: identifiers made by `ast.fresh`, each call a new context.
- [macro.hyg.mark] When an expansion's result is spliced, every quote-context identifier in it that has no mark receives the mark of this expansion. Identifiers that already have a mark keep it. Identifiers with use-site or fresh context are unchanged.
- [macro.hyg.resolve] Name resolution (§6) in spliced code:
  - a use-site identifier resolves as an identifier written at the invocation would, in its scopes (including bindings made by other use-site identifiers of the expansion);
  - an identifier with quote context (M, k) resolves to a binding made in spliced code by an identifier with the same name and the same (M, k) whose scope contains it; failing that, in the module scope of M, then the universe (E0301 if neither has it);
  - a fresh identifier resolves only to a binding made by an identifier with the same fresh context (E0301 otherwise).
- [macro.hyg.nested] An identifier made by `ast.ident` or `ast.parse_*` while evaluating an invocation that is itself in spliced code takes the context and mark of that invocation's callee name (the `B` of `@B`), instead of use-site context of the outermost invocation.
- [macro.hyg.unique] The uniqueness rules `decl.shadow.local`, `decl.unique.module`, `decl.unique.params` and `decl.scope.labels` compare identifiers that have the same name, context and mark; identifiers of different contexts never conflict. (Two `@check.eq` in one block each declare their own `left`.)
- *Note:* a view of program text that is itself spliced code (a macro argument written in a quote of an outer expansion) carries the contexts and marks of its identifiers: they are identifiers that already have a mark (`macro.hyg.mark`), so they resolve as in the outer expansion, also after `ast.with_pos`.
- [macro.hyg.access] Visibility (§11.4) of a declaration named by an identifier, and of a field, member or variant named by a selection or literal element, is checked from the module of the name's context: M for quote context, the invoking module for use-site and fresh context. E0315 for a composite literal is checked from the module in which the literal's node was written (M for nodes of a quote, otherwise the invoking module).
- [macro.hyg.hidden] A module-scope declaration whose name has quote or fresh context is a **hidden declaration** of the invoking module: only identifiers with the same context and mark can refer to it. It may not be `pub` (E0923 at the invocation). Its canonical and display names (`type.name.canonical`, `fn.name.display`) use `NAME@K` for its name, where K identifies the module-scope invocation whose expansion declared it: an invocation or `InsertDecl` written in program text is numbered from 1 among those of its module in location order (display path, then position), whether or not it declares hidden declarations; an invocation or `InsertDecl` that is an item of the expansion of invocation K is `K.J`, where J numbers from 1 the invocations and `InsertDecl`s among that expansion's items, in order (`main.helper@3`, `main.Hid@3.1`). K therefore follows from the source and the expansions' results, not from the order in which expansions are performed.

### 24.6 Phasing

- [macro.phase.module] Every module-scope invocation and `InsertDecl` is a unit (§0.4) of the declaration phase, and so is each declaration it splices. For ordering (`decl.unique.module`, `diag.format.order`, `test.run.select`, `ct.cycle.report`) a spliced declaration is located at the invocation, and the declarations of one expansion follow their order in the result.
- [macro.phase.lookup] A lookup of a name in the module scope of module M (an unqualified name that no block scope declares, or a selection `m.X` of M) that finds neither a declaration of M nor a universe name, while M has module-scope invocations that are not yet expanded, is decided only after they have been expanded; then E0301 or E0312 applies. *Note:* a lookup that finds a name never waits: universe names cannot be redeclared (E0303) and module scopes have no shadowing, so a hit cannot change later.
- [macro.phase.body] An invocation in a function body, test body or constant initialiser is expanded when checking reaches it (in checking order, `diag.report.per_unit`), and its result is checked at that point. Macros cannot observe the types of their argument syntax.
- [macro.phase.cycle] If an expansion needs, for evaluating its call (the callee's body, its non-code arguments, `type_info` and its accessors, `ast.decl_of`, tag and doc queries), a declaration, type or name that can be produced or completed only after that expansion, the program is in error (E0907, reported by `ct.cycle.report` at the first invocation of the cycle). This includes a name that is declared nowhere, looked up while completing a declaration that the expansion needs: the lookup waits for the expansion (`macro.phase.lookup`), which needs the declaration, so a misspelled field type of a struct that a module-scope derive reads is E0907 at the invocation, not E0301.

### 24.7 Locations in generated code

- [macro.loc.direct] A source position is *direct* if it lies in program text outside every `Quote`.
- [macro.loc.rule] The **location** of a construct of spliced code is the position of its first token if that position is direct and in the file of the invocation; such positions come from program text (macro arguments, `ast.decl_of`) and from `ast.with_pos` with a node that has a direct position. Otherwise (a position in a quote, none, or one in another file, e.g. from `ast.decl_of` of a type of another module) it is the location of the invocation (its `@`, or its `#insert`) whose expansion contains the construct, by this rule applied to that invocation if it is itself spliced. This location is the primary location (`diag.loc.primary`) of every diagnostic about the construct, and its location in trap reports (`trap.loc.generated`).
- *Note:* human-readable diagnostics should show the chain of invocations and the position in the quote that wrote the construct (`in the expansion of @json.derive at shapes.w:12:1, written by the quote at std/json/derive.w:41:13`). An implementation may provide a command that prints each expansion in canonical form (`w expand`); trap reports may carry the same lines (`trap.report.expansion`).

### 24.8 Lints

```
lints :: import "tools/lints"
#lint lints.no_alloc_check                   // reports are warnings
#lint lint.deny(lints.documented)            // reports are errors

#tag lints.no_alloc
hash :: fn(s: string) -> u64 { … }
```

- [lint.enable] `#lint e` at module scope requires `e` to be a comptime-known value (E0486) of type `lint.Lint` (E0450 at `e`). It enables that lint for the module containing the item. A module runs each distinct enabled `Lint` value once.
- [lint.when] If and only if no error was reported for the program and `--lint` is not `off`, the implementation performs a **lint run** for every pair of a module and a lint enabled in it. A lint run is one compile-time evaluation of `l.run(view, alloc, sink)`, where `view` gives read access to the checked program (§18.11), `alloc` allocates in the evaluation's private heap and `sink` is a `diag.Sink` provided by the implementation. Lint runs are isolated (`ct.isolated`). A trap or an exceeded limit is E0901–E0903 at the `#lint` operand.
- [lint.report] Each call of the sink's `report` with error `err`, location `loc` and message `msg` produces one **lint diagnostic** at `loc`, whose name (its **lint name**) is `error_name(err)`; `err` must not be `ok` (a `requires` trap otherwise). The message is not normative.
- [lint.add] `--lint-add=EXPR` (§20.2) enables a lint without editing sources: `EXPR` is checked and evaluated as the operand of a `#lint` item (`lint.enable`, with the same errors) of the root module, parsed from the text `EXPR` alone as one `Expr`, that enables its lint for every module of the project package (`mod.package`; not for `std`) instead of its own module. Its diagnostics, syntax errors included, are located in a file with the display path `--lint-add` whose one line is `EXPR` (`--lint-add:1:6: E0312`), and so is a lint report without a position (`std.lint.loc`). A lint that both `--lint-add` and a `#lint` item enable in a module runs once there (`lint.enable`).
- [lint.add.scope] A name of `EXPR` is looked up in the root module's scope and the universe; a name `N` that neither declares denotes the module `std/N` where that module exists, as if imported, so `--lint-add=lint.switch_else` needs no `lint :: import "std/lint"`. The modules loaded only for `EXPR` are not part of the program (`mod.program`): `--lint-add` changes neither the program's behaviour (`lint.no_effect`) nor its error and type ids.
- *Note:* a survey of a whole program for one run: `w check --lint-add=lint.switch_else prog`; after adding a member to `shapes.Shape`, `w check --lint-add='lint.switch_else_of(shapes.Shape)' prog` lists the `else` clauses that now take it; `--lint-add='lint.deny(lint.switch_else)'` makes the reports errors.

```
  w check --lint-add=lint.switch_else prog
        │
        ├─ load: prog's modules ─ then std/lint (and std/N for each N. in EXPR), outside the program
        ├─ check: EXPR as `#lint EXPR` of the root module, file `--lint-add`
        │         (names: root module → universe → std/N)
        └─ lint runs: (main, lint) (a/b, lint) … one per project module; std is not linted
```
- [lint.severity] A lint diagnostic is a **warning** unless the `Lint` value has `deny` set or `--lint=deny` is given; then it is an error (`diag.lint.status`).
- [lint.inputs] A lint run depends only on the lint, the linted module (its sources and expansions) and the declarations, types and tags of other modules that it reads through the view.
- [lint.no_effect] Lint runs do not change the program: apart from the diagnostics, compiling with lints on or off produces the same program.

## Appendix A. Universe scope

**Types:** `bool` `i8` `i16` `i32` `i64` `int` `u8` `u16` `u32` `u64` `uint` `f32` `f64` `rune` `string` `Error` `rawptr` `any` `type` `TypeInfo` `IntInfo` `ArrayInfo` `EnumInfo` `FnInfo` `FieldInfo` `MemberInfo` `VariantInfo` (§13.7), `bytes` (§5.22); aliases `System`, `Allocator`, `NoDetail`, `StaticId` (from `std/core`, §13.11); `code` (§24.1).

**Constants:** `ok` (keywords `true`, `false`, `none` are literals).

**Builtin functions** (not values; cannot be stored or passed, E0465):

| Builtin | Signature / meaning |
|---|---|
| `len(x)` | `int`: arrays, `*[N]T`, slices, strings; `bytes` |
| `cast(T, x)`, `truncate(T, x)`, `bitcast(T, x)` | §7.9 |
| `to_any(p)`, `from_any(T, a)`, `any_is(a, T)`, `any_id(a)`, `any_type_name(a)` | §5.16, §12.5 |
| `unwrap(o)` | `?T -> T`, traps (`unwrap`) on `none` |
| `min(a, b)`, `max(a, b)` | same integer, float or `rune` type |
| `abs(a)` | signed integer (traps `overflow` on MIN) or float |
| `add_checked`, `sub_checked`, `mul_checked` | `(a: T, b: T) -> (T, bool)` |
| `size_of(T)`, `align_of(T)` | `int`, comptime-known |
| `type_of(e)`, `type_name(T)`, `type_id(T)`, `is_zeroable(T)` | §13.7 |
| `error_name(e)`, `error_message(e)` | `string` |
| `panic(fmt, args…)` | traps (`panic`); a terminating statement; `fmt` is a string literal formatted as §16 |
| `old(e)` | only in `ensures` |
| `type_info(T)`, `field_info(T, i)`, `member_info(T, i)`, `variant_info(T, i)`, `param_info(T, i)`, `result_info(T, i)` | §13.7 |
| `build_option(name)` | `string`, comptime-known, §13.10 |
| `static_id(R, key)`, `static_key(id)`, `static_count(R)`, `static_at(R, i)` | §13.11 |

- [builtin.args.count] A builtin called with the wrong number of arguments is an error (E0460 at the first excess argument, E0461 at the builtin's name).
- [builtin.args.kind] An argument of a kind the builtin does not accept (e.g. `len` of an integer, `to_any` of a non-pointer, `unwrap` of a non-optional, `abs` of an unsigned integer, `min` of two different types, a non-type where a type is required) is an error (E0467 at the argument).
- [builtin.minmax.expected] **Expected types of `min`, `max` and `abs`.** These builtins return their argument type, so the expected type of the call reaches untyped arguments as for a binary operator (`expr.expected.positions`): `abs(a)` types `a` with the call's expected type; `min(a, b)` and `max(a, b)` type `b` first (without an expected type) and then `a` with `b`'s type when `a` is an untyped literal expression and `b` is not; otherwise they type `a` with the call's expected type and then `b` with `a`'s type. An expected type that an untyped argument cannot take is ignored for it (`expr.untyped.default`). So `x : u8 = min(3, 4)` and `E : u8 : max(1, 2)` compare two `u8`, `y : f64 = max(1, 2.5)` two `f64`, `min(n, 1)` with `n : i32` two `i32`, while `z := max(1, 2.5)` is an error (`int` and `f64`, E0467 at `2.5`).
- [builtin.minmax.float] For floats, `min(a, b)` and `max(a, b)` are defined on every pair of values and their result is always one of the operands, bit for bit: if `a` is NaN the result is `a`; otherwise, if `b` is NaN the result is `b`; otherwise it is the smaller (for `max`: the larger) operand, where `-0.0` counts as smaller than `0.0` (`min(0.0, -0.0)` is `-0.0`, `max(-0.0, 0.0)` is `0.0`). Compile-time evaluation, interpreters and every target give the same result.
- [builtin.panic.format] `panic`'s format follows `assert.format.literal`, `assert.format.count` and `assert.format.types` (E0610–E0612).

## Appendix B. LL(1) notes

The grammar is LL(1) with one token of lookahead and no symbol table, given these points of care, all decided locally:

1. **Cover grammar for simple statements.** `SimpleStmt` parses an `ExprList` first and decides from the next token (`:=`, `=`, `op=`, `::`, `:`, or none) what it was; restrictions on the left side are checked after parsing (§3.2). The same technique is used for `Cond` (`if x := e`), `Elem` (`field = e`) and `Result` (`name: T`).
2. **Labels.** After `IDENT :`, the token `while`/`for`/`parallel` (which cannot start a type) selects a label.
3. **Results.** After `->`, `(` always starts a result list.
4. **Function literal vs. type.** Decided by the type-context flag and, in expression context, by whether contracts or a block follow; the parser skips one automatic `;` before `requires`, `ensures` or `{` after a signature (§3.4). This is the only place where a token after an automatic `;` is examined.
5. **Composite literals** are introduced by the distinct token `.{`, so `if x == y {`, `for x in xs {`, and `switch e {` are never ambiguous with literals. A literal after a type prefix applies to the whole prefixed type (§3.3).
6. **Prefix vs. infix.** `*`, `&`, `-` and `[` are prefix (type/address/negation/array-type) at the start of a `Unary` and infix/postfix after an operand; the position decides.
7. **Selection vs. deref vs. literal** after an operand is decided by the token: `.` IDENT, `.*`, `.{`.
8. **`enum` backing type** is present iff `enum` is not followed by `{`.
9. **Switch clauses** end at `case`, `else` or `}`, none of which can start a statement. An `else` directly after the block of an `if` always belongs to that `if` (so in a case clause, `if c { … } else: …` on one line is a syntax error; end the `if` with a newline or `;` first). Likewise an `else` directly after a define, an assignment or a call statement begins an `OrElse` (§8.12): `case 1: f() else: …` on one line is a syntax error.
10. **Directives** are distinct tokens: `#run`, `#system`, `#foreign` and `#export` start an Operand; `#unchecked` starts a statement; `#insert` starts an Operand (so in statement position it is a `SimpleStmt`) and a top-level declaration. The operand of `#foreign STRING` is parsed in type context.
11. **Spread arguments** start with `..`, which cannot start an `Expr`; a variadic parameter's `..` follows the `:` and cannot start a `TypeExpr`.
12. **Parallel statements.** After `parallel ( Expr )`, `for` selects a loop and `worker` or `{` a task block; in a loop, the `ForHead` expression ends at `reduce`, `worker` or `{` (keywords, never part of an `Expr`).
13. **Macro invocations.** `@` is a distinct token and starts only a `MacroCall`; its path `IDENT { "." IDENT }` is followed by a mandatory `(` and is decided token by token. Whether an argument is passed as syntax is decided by the checker from the callee's parameter types, never by the parser.
14. **Trailing blocks.** A `{` directly after a `SimpleStmt`'s `ExprList` is never valid otherwise (no statement continues with `{`), so `ExprList Block` is decided by that token; that the `ExprList` is a single invocation is a shape check (`syn.simple.shape`). The `{` must be on the line of the `)`: after a line break, the automatic `;` ends the invocation.
15. **Quotes.** `#quote` is followed by `(`, which selects an expression, or `{`, which selects a `QuoteList`. In a `QuoteList`, `pub`, `test`, `#tag`, `case` and `else` cannot start a `Stmt`, so items are decided by their first token; a `CaseClause`'s statements end at `case`, `else`, `#tag` or `}`, as in a `switch`.
16. **Unquotes.** `$(` is one token, distinct from `$`. Right after it, `..` selects a list splice. In `Param`, `Field`, `Member` and `Variant`, an item that starts with `$(` is a list splice if `..` follows, and otherwise a `Name` after which the production continues as for an IDENT (`:` or `=`, or the end of the item): a left factoring of `$(`, not a second token of lookahead. In statement position `$(n) :: e` and `$(l): while …` are parsed by the `SimpleStmt` cover grammar, whose shape check accepts an `Unquote` wherever it accepts an IDENT. The leading list splices of a `SwitchStmt` come before its first `case`, so `case` after an unquote item is never ambiguous.
17. **Tags and lints.** `#tag` starts only list items (top level, field, member and variant lists, quote lists) and case items of a `switch` (it cannot start a statement, so it ends a clause's statements), and `#lint` only top-level items. Lines that end in `)` (invocations, unquotes) or `}` (quotes, trailing blocks) end statements as before.

FIRST sets of the `Unary` alternatives are disjoint: PrefixOp `{- ! ~ &}`, TypeOp `{* ? [}`, Operand `{IDENT INT FLOAT CHAR STRING true false none ( . .{ $ fn unsafe struct enum union distinct import error #run #system #foreign #export}` (plus `@ #insert #quote $(`, which are disjoint from the others). No statement-level construct starts with a token in FIRST(Expr) except `SimpleStmt`, and `unsafe` at statement start is always followed by `{` (`UnsafeStmt`), while `unsafe fn` occurs only inside expressions. At top level, `pub`, IDENT, `$(` (`Name`), `test`, `#insert`, `@`, `#tag` and `#lint` select the alternative of `TopDecl`.

## Appendix C. Diagnostic codes

The code and primary location are normative (§0.4); the condition column summarises the rule, which is authoritative. "first token of X" is abbreviated "X". Codes are never reused; gaps are reserved, and retired codes are listed in Appendix E.

### E00xx — program, entry point, tests, unsupported features

| Code | Condition | Primary location | Rule |
|---|---|---|---|
| E0001 | use of a [later] feature the implementation leaves out | first token of the construct | `conf.impl.later`, `conf.later.report` |
| E0002 | the root module declares no `main` | line 1, column 1 of the root module's first file (sorted) | `entry.main.sig` |
| E0003 | `main` does not have type `fn(sys: *System) -> int` | the name `main` | `entry.main.sig` |
| E0004 | duplicate test name in a module | the later test's STRING | `test.decl.unique` |
| E0005 | test parameter not of type `*System` | the parameter name | `test.decl.param` |

### E01xx — lexical

| Code | Condition | Primary location | Rule |
|---|---|---|---|
| E0101 | invalid UTF-8 | first byte of the invalid sequence | `lex.src.utf8` |
| E0102 | byte-order mark | 1:1 | `lex.src.bom` |
| E0103 | NUL byte | the NUL | `lex.src.nul` |
| E0104 | CR not followed by LF | the CR | `lex.src.cr` |
| E0105 | character not permitted outside comments and literals (non-ASCII, control character, `\`) | the character | `lex.src.charset`, `lex.src.stray` |
| E0106 | unknown directive | the `#` | `lex.directive.known` |
| E0107 | `#` not followed by an identifier | the `#` | `lex.directive.form` |
| E0108 | `$` not immediately followed by an identifier | the `$` | `lex.token.dollar` |
| E0109 | `@` not immediately followed by an identifier | the `@` | `lex.token.at` |
| E0110 | misplaced `_` in a number literal | first byte of the literal | `lex.int.underscore`, `lex.float.underscore` |
| E0111 | decimal literal with a leading zero | first byte of the literal | `lex.int.leading_zero` |
| E0112 | missing or invalid digit for the base, or a letter/digit/`_` directly after a literal | first byte of the literal | `lex.int.digits`, `lex.int.suffix` |
| E0113 | integer literal greater than 2⁶⁴ − 1 | first byte of the literal | `lex.int.max` |
| E0114 | float exponent without digits | first byte of the literal | `lex.float.exponent` |
| E0120 | unterminated string literal (LF or end of file before `"`) | the opening `"` | `lex.string.unterminated` |
| E0121 | unterminated raw string | the opening backtick | `lex.raw.unterminated` |
| E0122 | character literal empty or with more than one character | the opening `'` | `lex.char.one` |
| E0123 | unterminated character literal | the opening `'` | `lex.char.unterminated` |
| E0124 | unknown escape sequence | the `\` | `lex.escape.unknown` |
| E0125 | malformed `\x` escape | the `\` | `lex.escape.x` |
| E0126 | malformed `\u{…}` escape | the `\` | `lex.escape.u` |

### E02xx — syntax

| Code | Condition | Primary location | Rule |
|---|---|---|---|
| E0201 | unexpected token | `diag.loc.syntax` | `syn.grammar.full` |
| E0210 | expression statement that is not a single call (with §24: a call, `#insert` or macro invocation); an `else` clause after an expression statement that is not a call | the first expression | `syn.simple.shape`, `stmt.expr.call`, `syn.else.shape` |
| E0211 | left side of `:=` not identifiers | the first offending left expression | `syn.simple.shape` |
| E0212 | `op=`, `::`, `:` or a label with more than one left element | the second left element | `syn.simple.shape` |
| E0213 | left side of `::`, `:` or a label not an identifier | the left element | `syn.simple.shape` |
| E0214 | left side of `:=` in a condition not an identifier | the left expression | `syn.cond.ident` |
| E0215 | label on a task block | the label | `syn.parallel.label` |
| E0216 | reduction operator not `+ * & \| ^ min max` | the operator | `syn.reduce.op` |
| E0217 | `name = value` element whose name is not an identifier | the name expression | `syn.expr.elem_named` |
| E0218 | results partly named | the first result whose namedness differs | `syn.results.all_or_none` |
| E0219 | result name not an identifier | the name expression | `syn.results.named` |
| E0220 | contracts without a body | the first token of the signature (`fn`, or `unsafe`) | `syn.fn.contract_body` |
| E0221 | module-level variable | the name | `syn.top.no_vars` |
| E0222 | unquote `$(` outside a `#quote` | the `$(` | `syn.unquote.where` |
| E0223 | `#quote` inside a `#quote` | the inner `#quote` | `syn.quote.nest` |
| E0224 | `#tag` not followed by an item it can apply to | the `#tag` | `syn.tag.target` |
| E0225 | list splice `$(..e)` outside a list position | the `..` | `syn.unquote.list` |
| E0290 | syntax nesting limit exceeded | the token that exceeds it | `limit.nest.syntax` |

### E03xx — declarations, scope, modules

| Code | Condition | Primary location | Rule |
|---|---|---|---|
| E0301 | undefined name | the identifier | `decl.scope.undefined` |
| E0302 | name declared twice in a module (other than a repeated identical import) | the later declaration's name | `decl.unique.module`, `decl.unique.import` |
| E0303 | module-scope declaration of a universe name | the name | `decl.unique.universe` |
| E0304 | local declaration of a name already declared in the function (shadowing or redeclaration) | the new name | `decl.shadow.local`, `stmt.define.enclosing` |
| E0305 | duplicate parameter name | the later parameter's name | `decl.unique.params`, `fn.param.names` |
| E0309 | cycle in the evaluation of constants or types | the name of the cycle's first declaration | `decl.order.cycle` |
| E0311 | module used other than as the left operand of `.` | the module name | `expr.select.module_only`, `mod.value.select_only` |
| E0312 | module has no such declaration | the selected name | `expr.select.kinds` |
| E0313 | declaration of another module is not `pub` | the selected name | `mod.vis.internal` |
| E0314 | access to an internal field outside its module | the field name | `mod.vis.field_access` |
| E0315 | non-empty literal of a struct with internal fields outside its module | the literal | `mod.vis.field_literal`, `expr.lit.struct_internal` |
| E0316 | import at block scope | `import` | `mod.import.where` |
| E0317 | `import` not the entire initialiser of a module constant | `import` | `mod.import.where` |
| E0318 | invalid import path | the STRING | `mod.import.path`, `mod.import.main` |
| E0319 | import path names no module | the STRING | `mod.import.resolve` |
| E0320 | module imports itself | the STRING | `mod.import.self` |
| E0321 | import with a type annotation | the type | `mod.import.where` |
| E0323 | function literal refers to a runtime local or parameter of an enclosing function | the identifier | `fn.literal.no_capture` |
| E0324 | `_` read as a value | the `_` | `lex.ident.blank` |
| E0325 | `error STRING` not the entire initialiser of an untyped module constant | `error` | `err.decl.where` |
| E0326 | empty error message | the STRING | `err.decl.message` |
| E0327 | constant whose type contains a pointer, slice, `any` or `rawptr` | the constant's name | `decl.const.no_refs` |
| E0330 | variable without initialiser of a non-zeroable type | the declared type | `decl.init.zeroable_var` |

### E04xx — types (E040x–E042x) and expressions (E044x–E049x)

| Code | Condition | Primary location | Rule |
|---|---|---|---|
| E0401 | type position holds a value that is not a type | the expression | `type.expr.position` |
| E0403 | `??T` | the outer `?` | `type.opt.nested` |
| E0405 | `[_]` outside a composite literal's type | the `[` | `type.array.infer_len` |
| E0406 | array length not of an integer type | the length expression | `type.array.len` |
| E0408 | negative array length | the length expression | `type.array.len` |
| E0410 | duplicate field name | the later field's name | `type.struct.unique` |
| E0411 | duplicate enum member name | the later member | `type.enum.dup_name` |
| E0412 | duplicate variant name | the later variant | `type.union.unique` |
| E0413 | enum without members / union without variants | `enum` / `union` | `type.enum.nonempty`, `type.union.nonempty` |
| E0414 | enum backing type not an integer type | the backing type | `type.enum.backing` |
| E0416 | enum member value does not fit the backing type | the member name | `type.enum.fit` |
| E0417 | two enum members with the same value | the later member's name | `type.enum.dup_value` |
| E0418 | union with more than 65536 variants | `union` | `type.union.max` |
| E0419 | type contains itself by value | the type's declaration name (anonymous: its keyword) | `type.struct.recursive` |
| E0420 | type size 2⁶² bytes or more | the type expression | `type.size.max` |
| E0421 | `distinct type` | `distinct` | `type.distinct.not_type` |
| E0422 | `$` parameter in a function type | the `$` | `type.fn.no_dollar` |
| E0425 | `Error(…)` other than as the last result of a function type or literal, or with other than one argument | `Error` | `err.detail.where` |
| E0426 | detail type not zeroable | the detail type expression | `err.detail.type` |
| E0427 | runtime function with an `Error` result lacks or misnames `#tag rt.implements` | the function's declaration name | `err.trace.runtime` |
| E0440 | literal value does not fit its type | the literal expression | `expr.untyped.int`, `expr.untyped.char`, `expr.untyped.fit`, `expr.untyped.float_value` |
| E0441 | comptime-known expression traps: overflow, division, shift | the runtime trap location (§17.3) | `ct.known.fold`, `expr.untyped.binary` |
| E0442 | comptime-known expression traps: bounds, string boundary | the runtime trap location | `ct.known.fold`, `type.array.index_ct` |
| E0443 | comptime-known expression traps: cast | the runtime trap location | `ct.known.fold` |
| E0444 | comptime-known expression traps otherwise (e.g. `unwrap(none)`, a type-information accessor whose requirement is violated) | the runtime trap location | `ct.known.fold`, `ct.typeinfo.def` |
| E0445 | operands of different types | the binary expression; for `expr.untyped.mixed`, the untyped literal expression | `expr.op.mismatch`, `type.int.same`, `expr.untyped.mixed` |
| E0446 | operator not defined on the operand type | the operator expression (prefix: the operator) | `expr.op.undefined` |
| E0450 | value not assignable to the required type (including a detail operand, and function types that differ in their detail types) | the value | `expr.assignable`, `err.detail.return`, `err.detail.identity` |
| E0451 | `.{`, `.m` or `none` without a usable expected type | the `.{` / `.` / `none` | `expr.lit.untyped`, `expr.implicit.expected` |
| E0453 | no such field, member, variant or selection | the selected name | `expr.select.kinds`, `expr.select.none` |
| E0454 | selection through two levels of pointers | the selected name | `type.ptr.autoderef` |
| E0455 | variant used with the wrong payload form; `u.v` on a payloadless or optional-payload variant | the variant name | `type.union.construct`, `type.union.inspect_bad` |
| E0456 | indexing or slicing a value of a type that does not allow it | the indexed expression | `expr.index.types`, `expr.slice.types` |
| E0457 | index or slice bound not an integer | the bound | `expr.index.types`, `expr.slice.types` |
| E0458 | slicing an array that is not a place | the sliced expression | `expr.slice.types` |
| E0459 | calling a value that is not callable | the callee | `expr.call.callee` |
| E0460 | too many arguments | the first excess argument | `expr.call.args`, `builtin.args.count` |
| E0461 | not enough arguments | the callee | `expr.call.args`, `builtin.args.count` |
| E0462 | call with several results used as one value | the call | `expr.call.results` |
| E0463 | call without results used as a value | the call | `expr.call.results`, `decl.const.value` |
| E0464 | a type called like a function | the call | `expr.call.type_conv` |
| E0465 | builtin used as a value | the builtin's name | `expr.call.builtin_value` |
| E0467 | builtin argument of a kind it does not accept; conversion not permitted | the argument | `builtin.args.kind`, `expr.conv.table` |
| E0469 | literal element of the wrong form (positional in a struct, named in an array) | the element | `expr.lit.struct`, `expr.lit.array` |
| E0470 | field given twice in a literal | the second element | `expr.lit.struct` |
| E0471 | array literal with neither 0 nor N elements | the literal | `expr.lit.array`, `decl.init.array_all` |
| E0472 | literal omits a field of non-zeroable type | the literal | `decl.init.struct_fields` |
| E0473 | empty literal of a non-zeroable type | the literal | `expr.lit.empty` |
| E0474 | non-empty literal of a union | the literal | `expr.lit.other` |
| E0475 | non-empty literal of a type that is not a struct or array | the literal | `expr.lit.other` |
| E0477 | assignment to something that is not a place | the target | `expr.place.assign`, `fn.param.immutable` |
| E0478 | `&` of something that is not an addressable place | the operand | `expr.addr.forbidden`, `expr.lit.value`, `mem.variant.no_ref` |
| E0481 | invalid spread | the `..` | `fn.variadic.spread_rules` |
| E0485 | a value of a compile-time-only type (`type`, `TypeInfo`, `code`, …) used at run time; a compile-time-only function needed at run time | the written type of a variable; the initialiser of a variable whose type is inferred; a binding's name; a call with a compile-time-only result; for a compile-time-only function, the call or name; otherwise the expression | `type.type.no_runtime`, `ct.materialise.refs`, `fn.variadic.any`, `code.type.ct_only`, `ct.only.runtime` |
| E0486 | expression must be comptime-known but is not | the expression | `type.array.len`, `type.enum.values`, `generic.arg.comptime`, `stmt.switch.values`, `type.expr.position`, `ct.only.body`, `ct.typeinfo.known`, `generic.def.rtdep` |
| E0490 | type nesting limit exceeded | the innermost type expression | `limit.nest.type` |

### E05xx — statements and instrumentation

| Code | Condition | Primary location | Rule |
|---|---|---|---|
| E0501 | call statement ignores an `Error` result | the call | `stmt.error.ignored_call` |
| E0502 | `Error` variable never read | the variable's name in its declaration | `stmt.error.unread_var` |
| E0503 | condition not `bool` | the condition | `stmt.if.bool`, `stmt.while.loop` |
| E0504 | `x := e` condition where `e` is not optional; the right side of an `else` clause neither an error function's call nor optional; the right side of `else return` not an error function's call | `e` | `stmt.if.unwrap`, `stmt.while.unwrap`, `stmt.else.optional`, `stmt.else.return` |
| E0505 | `break`/`continue` outside a loop | the keyword | `stmt.break.target` |
| E0506 | no enclosing loop with that label | the label | `stmt.break.label` |
| E0507 | label repeats an enclosing loop's label | the label | `decl.scope.labels` |
| E0508 | `break`/`continue` leaves a `defer` body | the keyword | `stmt.break.defer`, `stmt.defer.no_return` |
| E0510 | `return` (including `else return`) in a `defer` body | `return` | `stmt.defer.no_return`, `stmt.else.return` |
| E0511 | wrong number of return values | `return` | `stmt.return.count`, `err.detail.return` |
| E0512 | returned call's result types differ from the function's, or its detail type differs and neither is `NoDetail` (also for the call of `else return`) | the call | `stmt.return.call_types`, `err.detail.forward`, `stmt.else.return` |
| E0513 | function with results can reach the end of its body | the body's closing `}` | `stmt.term.missing` |
| E0514 | switch on a type that cannot be switched on | the operand | `stmt.switch.types` |
| E0515 | duplicate case value, variant or type | the duplicate | `stmt.switch.dup`, `stmt.switch.union`, `stmt.switch.any` |
| E0516 | switch not exhaustive and without `else` | `switch` | `stmt.switch.exhaustive` |
| E0517 | more than one `else` clause | the second `else` | `stmt.switch.one_else` |
| E0519 | malformed union case | the case item | `stmt.switch.union` |
| E0520 | malformed type-switch case | the case item | `stmt.switch.any` |
| E0521 | `for` over a type that cannot be iterated | the sequence expression | `stmt.for.seq_types` |
| E0522 | `for &x` over a range, string, `bytes` or non-place array | the sequence expression | `stmt.for.ref` |
| E0523 | range loop with two bindings | the second binding | `stmt.for.range_types` |
| E0524 | range bounds not integers of one type | the offending bound | `stmt.for.range_types` |
| E0525 | `:=` declares no new variable | the first left expression | `stmt.define.new` |
| E0526 | number of left elements and values differ | the first left expression (a call statement with an `else` clause: the call) | `stmt.define.multi`, `stmt.assign.count`, `err.detail.bind`, `stmt.else.error`, `stmt.else.optional` |
| E0527 | the block of an `else` clause can complete normally | `else` | `stmt.else.leaves` |
| E0528 | a name after the `else` of an optional | the first name | `stmt.else.optional` |
| E0532 | `else return .v`: the function's detail type is not a union with a variant `v` | `v` | `stmt.else.return_variant` |
| E0533 | `else return .v`: the payload of `v` is not the call's detail type (nor absent for a `NoDetail` call) | `v` | `stmt.else.return_variant` |
| E0550 | [later] `break`/`return` leaves a parallel loop body | the keyword | `par.loop.exits`, `stmt.break.parallel` |
| E0551 | [later] captured variable assigned or addressed | the target / operand | `par.shared.readonly` |
| E0552 | [later] write through a shared reference | the target | `par.shared.no_write` |
| E0553 | [later] own-slot rule violated | the offending use of the slice | `par.shared.own_slot` |
| E0554 | [later] shared mutable reference flows into impure code or storage | the offending expression | `par.shared.pure_only` |
| E0555 | [later] reduction rule violated | the offending use | `par.reduce.rules` |
| E0556 | [later] task-block statement is not a task | the statement | `par.task.form` |
| E0557 | [later] task target assigned by two tasks or mentioned elsewhere | the second mention | `par.task.targets` |
| E0558 | [later] exclusive-argument type rule violated | the argument | `par.task.exclusive` |
| E0559 | [later] pool or scratch expression of the wrong type | the expression | `par.loop.pool`, `par.worker.binding` |

### E06xx — functions and contracts

| Code | Condition | Primary location | Rule |
|---|---|---|---|
| E0601 | contract not `bool` | the clause expression | `fn.contract.bool` |
| E0602 | contract or assert (or `@prof.count` amount) calls an impure function | the call | `fn.contract.pure` |
| E0603 | … calls through a function value | the call | `fn.contract.pure` |
| E0604 | … calls `panic` | the call | `fn.contract.pure` |
| E0605 | `old` outside `ensures` | `old` | `fn.old.where` |
| E0606 | `old` operand refers to a result or contains `old` | the result name / inner `old` | `fn.old.operand` |
| E0607 | compile-time `requires` violated at instantiation | the call | `fn.requires.ct_params`, `generic.req.inst` |
| E0608 | constant-argument `requires` violated | the call | `fn.requires.const_args` |
| E0609 | assert/audit condition not `bool` | the condition | `assert.cond.bool` |
| E0610 | assert/panic message not a string literal | the message argument | `assert.format.literal` |
| E0611 | placeholder count differs from argument count | the message literal | `assert.format.count` |
| E0612 | message argument of a compile-time-only type | the argument | `assert.format.types` |
| E0613 | `_` returned where not permitted (including as the detail operand); `else return` outside an error function | the `_`; `return` | `fn.placeholder.where`, `err.detail.return`, `stmt.else.return` |
| E0614 | `_` returned together with the literal `ok` | `ok` | `fn.placeholder.not_ok` |
| E0615 | variadic parameter not last, `$`, or of type `type` | the `..` | `fn.variadic.last`, `fn.variadic.not_ct` |
| E0616 | duplicate result name, or result name equal to a parameter name | the result name | `fn.result.unique` |
| E0617 | `return` with a detail operand whose error operand is the literal `ok` | `ok` | `err.detail.return` |

### E07xx — memory, unsafe code, C interop

| Code | Condition | Primary location | Rule |
|---|---|---|---|
| E0701 | call of an `unsafe fn` outside an unsafe context | the call | `expr.call.unsafe`, `mem.unsafe.context` |
| E0702 | `cast` between `rawptr` and `uint` outside an unsafe context | `cast` | `mem.unsafe.context` |
| E0703 | other `rawptr` operation in safe code | the operation | `mem.unsafe.rawptr` |
| E0704 | `#foreign` type not an `unsafe fn` type | the type | `ffi.foreign.unsafe` |
| E0705 | `#foreign` parameter or result type not C-compatible | that type | `ffi.foreign.ctypes` |
| E0706 | `#foreign` function with more than one result | the second result | `ffi.foreign.ctypes` |
| E0707 | empty `#foreign` symbol name | the STRING | `ffi.foreign.name` |

### E08xx — generics

| Code | Condition | Primary location | Rule |
|---|---|---|---|
| E0801 | `$` outside a parameter declaration, parameter type or generic result type | the `$` | `generic.dollar.where` |
| E0803 | parameter or result type pattern that cannot be matched | the parameter or result type | `generic.infer.pattern`, `generic.infer.expected` |
| E0804 | argument type does not match its pattern | the argument | `generic.infer.mismatch` |
| E0805 | inferred variable bound to two different types | the argument binding it again | `generic.infer.twice` |
| E0806 | inferred variable left unbound | the call | `generic.infer.unbound`, `fn.variadic.infer` |
| E0807 | generic function used as a value | the name | `generic.not_value`, `type.fn.generic_value` |
| E0808 | generic literal not the entire value of a constant declaration | `fn` | `generic.decl.form`, `fn.literal.generic` |
| E0809 | generic function or type function with a declared type | the name | `generic.decl.form` |
| E0810 | generic function with a `type` result and other results | the result list | `generic.typefn.result` |
| E0811 | local generic refers to a block-scope name of its enclosing function | the identifier | `generic.local.scope` |
| E0812 | instantiation needed while evaluating its own signature | the call | `generic.inst.cycle` |
| E0813 | `$` value parameter of a type that cannot be materialised | the parameter type | `generic.param.ct_type` |
| E0890 | instantiation nesting limit exceeded | the call | `generic.inst.depth`, `limit.inst.depth` |

### E09xx — compile-time execution

| Code | Condition | Primary location | Rule |
|---|---|---|---|
| E0901 | trap while executing a function at compile time | the compile-time expression (`#run`: its operand) | `ct.trap.error` |
| E0902 | compile-time step limit exceeded | as E0901 | `ct.limits`, `limit.ct.steps` |
| E0903 | compile-time heap limit exceeded | as E0901 | `ct.limits`, `limit.ct.heap` |
| E0904 | `#foreign` function called at compile time | the call | `ct.foreign` |
| E0905 | `type_id` evaluated at compile time (with §13.11: also `static_count`, `static_at`) | the call | `ct.type_id`, `ct.registry.ct` |
| E0906 | compile-time value cannot be materialised | the compile-time expression | `ct.materialise.refs` |
| E0907 | compile-time evaluation depends on its own result | the compile-time expression | `ct.cycle`, `ct.typeinfo.complete` |
| E0910 | [later] `#system` outside a `#run` operand or a non-`code` macro argument | `#system` | `ct.system.where` |
| E0911 | `#insert` operand not of type `code` (nor a call returning `(code, Error(D))`) | the operand | `macro.insert.operand` |
| E0912 | tag value of a type that is not materialisable or is compile-time-only | the tag expression | `decl.tag.value` |
| E0914 | tag on a constant that names a type declared elsewhere | the first tag's expression | `decl.tag.alias` |
| E0913 | `build_option` of a name that is not a build option | the argument | `ct.build.option` |
| E0920 | invocation callee not a module-scope function returning `code` or `(code, Error(D))` | the callee's last name | `macro.call.callee` |
| E0921 | macro returned an error (expansion failed) | `macro.fail.report` | `macro.fail.report` |
| E0922 | expansion result does not suit its position | the invocation | `macro.splice.category` |
| E0923 | `pub` hidden declaration | the invocation | `macro.hyg.hidden` |
| E0924 | unquote operand of a type not allowed in its position | the operand | `code.quote.convert`, `code.quote.splice` |
| E0925 | trailing block for a parameter that is not of type `code` | the `{` | `macro.call.block` |
| E0990 | macro expansion nesting limit exceeded | the invocation | `limit.macro.depth`, `macro.splice.nested` |
| E0991 | macro expansion size limit exceeded | the invocation | `limit.macro.nodes`, `macro.splice.nested` |

## Appendix D. Rule-ID areas

The first component of a rule identifier names its area. `tools/rule_ids.sh` lists all identifiers with their sections.

| Area | Section | Area | Section |
|---|---|---|---|
| `conf` | §0.2–0.3 conformance, identifiers | `fn` | §9 functions, contracts, purity, display names |
| `diag` | §0.4 diagnostics | `err` | §10 errors |
| `limit` | §0.5 implementation limits | `mod` | §11 modules |
| `lex` | §2 lexical structure | `generic` | §12 generics |
| `syn` | §3–4 grammar, precedence | `ct` | §13 compile-time execution |
| `type` | §5 types | `mem` | §14.1–14.11 memory and safety |
| `decl` | §6 declarations and scope | `ffi` | §14.12 C interop |
| `expr` | §7.1–7.11 expressions | `ctarget` | §14.13 the `c` target |
| `obs` | §7.12 observable behaviour | `par` | §15 concurrency |
| `opt` | §7.13 permitted optimisations | `assert` | §16 asserts |
| `stmt` | §8 statements | `trap` | §17 traps |
| `entry` | §18.1 entry point | `core` | §18.2–18.3 `std/core` |
| `std` | §18.4–18.13 library | `test` | §19 tests |
| `build` | §20 build modes and driver | `lint` | §24.8 lints |
| `instr` | §23 instrumentation (`instr.prof`, `instr.prim`: §23.9) | `builtin` | Appendix A |
| `code` | §24.1–24.3 code values, quotes, `std/ast` | `macro` | §24.4–24.7 invocations, splicing, hygiene, phasing, locations |

Topics within areas: `decl.tag` (§6.6 tags), `ct.typeinfo` (§13.7), `ct.only` (§13.9 compile-time-only functions), `ct.build` (§13.10 build options), `ct.registry` (§13.11 static registries), `std.ast`, `std.lint`, `std.macro` (§18.10–18.13), `diag.lint` (§0.4 lint diagnostics).

## Appendix E. Retired identifiers

Rule identifiers (§0.3) and diagnostic codes (Appendix C) that were removed, with what replaced them. They stay reserved: no rule or code reuses them (`tools/rule_ids.sh` checks this).

| Retired | Replaced by |
|---|---|
| `type.opt.type` | `?type` is a compile-time-only type (`ct.only.opt`) |
| E0404 | as `type.opt.type`; no longer reported |
| `type.fn.no_type_result` | a function with a `type` result is a type function (§12.3) or a compile-time-only function (`ct.only.fn`) |
| E0423 | as `type.fn.no_type_result`; no longer reported |
| `generic.param.type_needs_dollar` | `generic.param.type_plain` (the same rule, renamed: a non-`$` `type` parameter makes the function compile-time-only) |
| E0424 | a non-`$` parameter of type `type` is no longer an error (`generic.param.type_plain`) |
| `ct.typekind.def` | `type_info` (`ct.typeinfo.def`): `type_info(T).integer != none` tests for an integer type, a `switch` on `type_info(T)` dispatches on the kind |
| `ct.typeinfo.offset` | the library function `std/meta.offset_of` (`std.meta.api`) |
| `ct.insert.splice` | `#insert` of a `code` value (`macro.insert.operand`); `ast.parse_expr` and `ast.parse_list` (§24.3) turn a string into code |
| `instr.zone.name` | the name rules of `@prof.zone` (`instr.prof.zone`) |
| E0530 | a `@prof.zone` or `@prof.count` name that is not comptime-known: E0486 (`instr.prof.zone`) |
| E0531 | an empty `@prof.zone` or `@prof.count` name: E0921 (`instr.prof.zone`) |
| `instr.count.name` | the name rules of `@prof.count` (`instr.prof.count`) |
| `v0.parse.full` | `conf.parse.full` |
| `v0.later.report` | `conf.later.report` |
| `v0.later.syntactic` | `conf.later.report`, which reports only the first [later] construct of each file |
| `v0.later.checked` | `conf.later.report` |
| `v0.later.order` | `conf.later.report` |
| `err.trace.buffer` | the error-return trace of §10.4 (`err.trace.stack` to `err.trace.effect`): a trace stack of records per thread of execution, read with `errors.trace` |
