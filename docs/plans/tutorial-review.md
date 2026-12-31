> **Planning input** for the roadmap milestone "TU: tutorial fixes"
> (`docs/roadmap.md`). A read-only review of docs/tutorial at 46c8b8a
> (2026-12-31). Some items are already fixed by E1 (the `else` clause,
> messages) and M7 (chapter 13). Repro files it names were not kept.
> **Retire:** delete this file when TU is done.

# Review of docs/tutorial (main, 46c8b8a)

Reviewed as an experienced C/Go/Rust/Zig programmer who is new to W. I read
the README and the 14 chapters in order, then the examples. I checked claims
against docs/spec.md and by running small programs with build/bin/w1. Those
programs are in this directory: reuse.w, shadow.w, fmtcount.w, enumprint.w,
nopub.w, rune.w, rune2.w, unread.w, forgo.w, sw.w. `sh docs/tutorial/check.sh`
passes: `tutorial-check: ok (52 transcripts)`.

Tags: **FIX** = an error or a misleading statement; **IMPROVE** = pedagogy,
coverage or prose; **LANGUAGE** = design feedback the tutorial exposes.

Overall the tutorial is good: it is accurate, the examples are checked, every
error is shown, and it explains why W works as it does. The main weaknesses:
- a few concrete errors (mostly in chapters 12 and 14);
- several everyday rules are never stated (no shadowing, how `:=` reuses names, `u.v` on unions, what `fmt` can print, `for v, i` order);
- ch7 is too dense and ch13 is too thin;
- there are no exercises or summaries;
- `_ =` and `if err != ok { return _, err }` appear on almost every page.

---

## README

- **IMPROVE** The section "How the tutorial is checked", the `--update`
  workflow and the "marked `<!-- update after M7 -->`" paragraph are written
  for maintainers. A reader doesn't need them on the front page. Move them to
  NOTES.md (or a CONTRIBUTING section) and keep one sentence: "every
  transcript is checked by `make tutorial-check`".
- **IMPROVE** "each one can be read alone once you know the first three" is
  not true. Ch7 needs ch4 (unions as details) and ch6 (allocators, `_`
  returns), and ch10 and ch14 need nearly everything. Say "chapters 1–7 in
  order; after that, mostly independent".
- **IMPROVE** Add a line for the intended reader: "a comparison with C, Go,
  Rust or Zig is given where W differs".

## 1. Getting started

- **FIX (small)** The `build/bin/w1` transcript with no arguments omits the
  exit status. w1 exits with 2, and the tutorial's own convention is to show
  `[exit status 2]`. The block is unchecked, so it can drift.
- **IMPROVE** The final section "How to read the rest of this tutorial"
  repeats the README almost word for word. Cut it to one line.
- **IMPROVE** For Go readers: `fmt.print` with `%` is not `Printf`. There are
  no verbs. A one-line note helps: "`%` takes any value; width and base come
  from wrappers such as `fmt.pad` and `fmt.hex` (chapter 9)".
- **IMPROVE** Say early what `fmt.print` can format: integers, floats,
  strings, runes, bools, `Error`. Everything else prints as `<type name>`
  (see LANGUAGE under ch4). A reader's first experiment will be printing a
  struct or an enum and getting `<main.P>`.

## 2. Values, types and control flow

- **IMPROVE (missing rule, important)** The tutorial never states W's
  no-shadowing rule or how `:=` reuses names. Both surprise Go and Rust
  programmers, and they explain the `err2`/`d2`/`cerr`/`terr` names that
  appear later:
  - a block-scope declaration may not reuse any name of the same function
    (E0304, `decl.shadow.local`);
  - `a, err := …` *assigns* an `err` already declared in the same block
    (`stmt.define.reuse`).
  Tested: `shadow.w` gives E0304 `'x' is already declared in this function`,
  and `reuse.w` (`p, err := …; xs, err := …` in one block) compiles. Add
  three lines here.
- **IMPROVE** Rune literals are untyped CHAR literals that can take any
  integer type (`expr.untyped.char`). That is why `b == '\n'` with `b: u8`
  works in ch8, and why `cast(u32, c) - '0'` works in ch7. Ch2 says only that
  "a literal such as `300` or `0.75`" adapts. Add CHAR, plus the fact that
  `rune` itself has no arithmetic (`c - '0'` with `c: rune` is E0446, tested
  in rune2.w).
- **IMPROVE** `x : T` gives the zero value. Add "(for types that have one,
  chapter 4)".
- **IMPROVE** C/Go comparison: `cast` traps where C silently truncates and Go
  silently wraps. Say "`cast` is Rust's `try_from().unwrap()`, `truncate` is
  Rust's `as`" for the two audiences.
- **IMPROVE** In collatz.w the switch labels "odd" and "two" for
  `steps % 4` are puzzling (1 and 3 are "odd", so 0 is "zero" and 2 is
  "two"). Use `case 0: "zero"`, `case 1, 3: "odd"`, `else: "two"`, or a
  clearer example.

## 3. Functions and contracts

- **IMPROVE** `sum.w` uses `*fmt.Writer`, and ch1 and ch3 use
  `*io.Writer`. Say once that `fmt.Writer` is an alias of `io.Writer`, or use
  one name throughout. Otherwise a reader assumes two types.
- **IMPROVE** `old(e)` is explained here and again in ch4 with the same
  wording. Keep it in ch4, where pointers exist, and have ch3 forward to it.
- **IMPROVE** The "fmt.print requires that its format has as many `%`…"
  sentence is a good hook. Show the actual diagnostic, because it doesn't
  mention the format (see LANGUAGE).
- **IMPROVE** Named results (`-> (r: int)`) "is not a variable": add "and so
  the name may be reused for a local". ch14's `top` declares
  `-> (entries: []Entry, err: Error)` and then `sorted, err := …`, which
  looks like a redeclaration.
- **IMPROVE (Zig/Rust readers)** "checked on every call, in every build
  mode": add "unlike C `assert`/Rust `debug_assert!`; `audit` is the
  `debug_assert`". The text half-says this. Make the mapping explicit.

## 4. Structs, enums and unions

- **IMPROVE (missing concept, used later)** `u.v` on a union yields `?P`
  (`type.union.inspect`). Ch11 (`type_info(T).integer != none`,
  `unwrap(type_info(t).record)`) and ch12 (`unwrap(ast.node(x).const_decl)`)
  rely on it, but it is never introduced. Add two lines after the switch
  example.
- **IMPROVE (Go readers)** `for v, i in xs` puts the value first, which is
  the reverse of Go's `for i, v := range`. The Go order compiles silently
  when the element type is `int` (tested in forgo.w: it prints `10 0`, `20 1`).
  Add a warning the first time the two-binding form appears (here, in
  `index_of`).
- **IMPROVE** "Why `p.*`… reads left to right like the rest of the type
  syntax (`*T`, `[]T`, `?T`)" is unconvincing, because those are *prefix*.
  The real argument (Zig's) is that postfix dereference chains without
  parentheses (`a.b.*.c` vs `(*a->b).c`). Reword.
- **IMPROVE** "add a variant, and the compiler lists every switch that has
  to learn about it". That is true, but the E0516 message doesn't say *which*
  member is missing (see LANGUAGE). Either show that or soften the claim.
- **IMPROVE** The `enum { add; sub; mul }` uses `;` and the `union` uses
  newlines. Say that both are allowed.
- **IMPROVE** Ch4 ends by saying there is no `==` on structs. Also say what
  *does* have `==`: numbers, strings (by content), `Error`, enums, optionals
  against `none`. Is there pointer equality?

## 5. Arrays, slices and strings

- **IMPROVE** `strings.w` discards the `Error` of `str.append`/`fmt.append`
  (`_ =`), right after ch1 said "most of the time you will check it". Either
  add a comment (`// OutOfMemory ignored for brevity`) or show the
  `builder_release` cleanup that ch10 and ch14 use.
- **IMPROVE** A variable named `list` (`list := str.finish(&b)`) collides
  with the module name `list` used from ch6 on. Rename it to `joined`.
- **IMPROVE** Slicing syntax is `a..b` in both `for` and indexing. Note for
  Rust readers that `..=` doesn't exist and that bounds are half-open
  everywhere.
- **IMPROVE** `for c, i in s` gives a *byte* offset, so `i` jumps
  (0,1,2,4). The output shows it, but call it out against Go (which behaves
  the same) and Rust (`char_indices`).
- **IMPROVE** The last paragraph cites `bytes` "(spec §5.22)", which is
  tagged [later] in the spec (NOTES item 2). Cut it, or move it to the
  chapter-end "more" list. A tutorial reader doesn't need it in ch5.

## 6. Memory

- **FIX** "C forbids returning the address of a local; Rust proves you
  don't." C does not forbid it. It is legal C, and *using* the pointer is
  undefined behaviour (compilers warn). Write: "In C, returning the address
  of a local compiles and using it is undefined behaviour; Rust rejects it;
  W allows it and checks it."
- **IMPROVE (concept before introduction)** `arena.w` uses `return _, err`.
  The `_` placeholder is only explained in ch7. Either explain it in one
  line here or reorder.
- **IMPROVE** `heap.w` names the second error `err2`, but
  `xs, err := mem.make(...)` is legal in the same block (tested in reuse.w).
  Use `err` and explain the reuse rule (see ch2). The tutorial teaches an
  unnecessary workaround.
- **IMPROVE** State that traps do not run defers (`stmt.defer.trap`). Ch2
  says output is flushed on a trap, and a reader will wonder about defers.
- **IMPROVE** The arena setup takes three names and two steps:
  `ar := mem.arena(...)`, `a := mem.arena_allocator(&ar)`, then pass `&a`.
  Explain why (the arena state vs the `Allocator` capability struct that
  points at it), because readers will hit the same thing with
  `testing.failing`/`failing_allocator` in ch14. See LANGUAGE.
- **IMPROVE** The `mem.tracking` paragraph and the `std/pool` paragraph
  are both one-sentence teasers without examples. Either give `pool` a
  10-line example (handles are an important alternative to pointers for
  graphs) or move both to a "more in std" list.
- **IMPROVE** The frame-region explanation (boxed locals, frame header) is
  more implementation than a tutorial needs. Keep the rule (taking a local's
  address is allowed and checked) and the cost (boxed locals don't live in
  registers), and link the spec for the mechanism.

## 7. Errors

- **IMPROVE (too long and dense)** This is the longest chapter (413 lines,
  5 programs). It introduces `Error`, details, the arity trick, std details,
  layered union details and forwarding rules. Split it into "7. Errors"
  (values, `_`, switch, E0502, why not exceptions) and "8. Error details"
  (details, layers, forwarding). Or move `settings.w` to the end as a
  worked example.
- **IMPROVE** `digit := cast(int, cast(u32, c) - '0')` (number.w, and again
  in detail.w and layers.w) is more convoluted than needed.
  `cast(int, c) - '0'` works (tested in rune.w). Use the simple form or
  explain the double cast.
- **IMPROVE** Every error and detail is `pub` in single-file programs. The
  text explains `pub` "so other modules can test for it", but `pub` is
  noise here and it isn't introduced until ch9. Without `pub` it works
  (nopub.w). Drop it or add "(habit; only matters in modules)".
- **IMPROVE** Say that the std-wide errors are re-exported:
  `mem.OutOfMemory`, `testing.OutOfMemory` and `core.OutOfMemory` are the
  same value (std/mem/mem.w:11, std/testing/testing.w:11). Ch14 compares
  with `testing.OutOfMemory`, and a reader will wonder whether it differs
  from `mem.OutOfMemory`.
- **IMPROVE** In the `settings.w` output `line 1: byte 1: invalid data`, the
  byte offset is relative to the *trimmed value*, not the line, which is
  confusing in an error message. The prose admits it ("the offset within
  the value"). Either fix the example (add the value's offset in the line,
  which also demonstrates enriching a detail) or say plainly that the
  message is ambiguous.
- **IMPROVE** `layers.w` uses `err2, d2` where reuse of `err, d` is legal in
  the same block. Same remark as ch6.
- **IMPROVE** A short comparison would help: "an `Error` is Go's `error`
  without the allocation, or Zig's error set without the inferred union; a
  detail is what Go puts in a wrapped error struct, but typed and free on
  success".
- **IMPROVE** Mention error-return traces (spec §10.4), or say they don't
  exist yet. Zig readers will ask.

## 8. Capabilities

- **IMPROVE** `to_any(state)` (fakefs.w) and `min(...)` are used without
  introduction. Add one line each. `to_any` is the counterpart of `from_any`
  and goes right next to it.
- **IMPROVE** `fakefs.w` is heavy as the *first* fake. A fake `io.Writer`
  that appends to a `str.Builder` (described in prose at the end) would be
  a gentler first example, with the file system fake as the second. The
  chapter currently promises the writer fake in prose only.
- **IMPROVE** "A capability is an ordinary struct of a `data: any` and
  some function values" is the key insight for Go and Rust readers. Add the
  comparison: "it is a hand-written vtable: an interface value in Go, a
  `&dyn Trait` in Rust, Zig's `std.mem.Allocator`".
- **IMPROVE** The chapter could show how a function that needs *two*
  capabilities is written (it does, with `count_lines(f, a, path)`), and
  state the parameter-order convention (capabilities, then allocator, then
  inputs) here rather than first in ch9.

## 9. Modules and the standard library

- **FIX (wording)** "The compiler reports at most one error per function
  (more precisely, per unit)". The spec (`diag.report.per_unit`) says *at
  least* one, with the first in checking order. Write "w1 reports the first
  error of each function", or describe the rule as the spec does.
- **IMPROVE** `peek.w`'s `len(s.items)` applies `len` to a `list.List`,
  which would be a type error even with access. It works as a demo only
  because E0314 comes first. Use `list.count(&s.items)`.
- **IMPROVE** "The first comment of a module's main file is its
  documentation." What is the "main file" (the one named after the
  directory)? Define it.
- **IMPROVE** Say here, not only in ch14, that imports are shared by all
  files of a module, so a second file must not repeat them. Go programmers
  expect imports per file (see LANGUAGE).
- **IMPROVE** The std table omits `std/math`, `std/thread`,
  `std/encoding`, `std/bits`, `std/pqueue`, `std/derive`, `std/enums`,
  `std/flags`, `std/soa`, `std/diag`. A one-line "also:" row would make
  the table complete.
- **IMPROVE** `error_message(ok)` prints "no error" (shop.out). Mention it,
  because the output line `take 3 apples: no error` looks odd.

## 10. Tests

- **IMPROVE (concept before introduction)** `@check.table(expect,
  .{ sys.alloc, 4, "IV" }, …)`. These positional `.{…}` rows are not a
  literal form the reader has seen. Outside a macro they would be E0451.
  Say that the rows are code that `check.table` turns into calls.
- **IMPROVE** `roman` names the builder clean-up `str.builder_release`,
  while ch6 and ch9 teach `release` as the convention. Mention the
  prefixed name (`str` has several types).
- **IMPROVE** The leak report's "innermost call outside std" is a great
  feature. Contrast it with traps in std, which lack this (ch14, NOTES
  item 3).
- **IMPROVE** Add an example or a transcript for `testing.failing` here,
  where it is introduced, even 10 lines. Currently it is prose here and an
  example only in ch14.
- **IMPROVE** Go comparison: "test blocks are like Go's `TestXxx` but
  named by a string and without `*testing.T`. Failure is a trap, so a test
  stops at its first failed check (unlike `t.Errorf`)". Is that the case?
  If so, say it.

## 11. Generics and compile-time execution

- **FIX/IMPROVE (misleading)** "A generic body is checked for real types,
  never as a template." Checking each instantiation with real types *is*
  how C++ templates and Zig comptime generics work. The sentence reads as
  the opposite. Reword: "Like Zig (and C++ templates), and unlike Rust or
  Go, the body is checked once per instantiation with the actual types; a
  type error in it is reported at that instantiation".
- **IMPROVE** `0..unwrap(type_info(t).record)` gets the field count. The
  reader isn't told that `.record`'s payload *is* the field count, or that
  `.record` means struct. Spell it out (see LANGUAGE).
- **IMPROVE** The difference between `$T: type` and `t: type` (the latter
  makes the whole function compile-time-only) is subtle and important.
  Give it its own short subsection with an error example (calling
  `padding(Packet)` without `#run`).
- **IMPROVE** `#foreign` is mentioned ("`#foreign` C functions can take W
  structs") but appears nowhere else in the tutorial. Either cut it or add
  "(FFI, spec §14.12)". Note also that only *C-compatible* structs qualify,
  not ones with strings or references (`ffi.ctype.def`).
- **IMPROVE** Rust readers will ask "where are trait bounds?". The answer
  ("a constraint is a `requires` on `$` parameters") is there but buried
  after the example. Put it in the opening paragraph.

## 12. Macros

- **FIX** "a macro that should evaluate an argument once stores it in a
  variable first, as `swap` does". `swap` evaluates both `$(a)` and `$(b)`
  twice (`tmp := $(a)` and then `$(a) = $(b)`). Tested in sw.w with
  `@swap(xs[next(sys.stdout, &i)], xs[3])`: `next` is called twice, and the
  result swaps the wrong elements (`1 4 3 1 i=2`). Either change the
  sentence ("`swap` splices each argument twice, which is fine for plain
  variables") or add a `@twice`-style example that stores once. Also add
  the warning that macro arguments that are places are re-evaluated.
- **IMPROVE** In `printer`, the inner quote refers to `w` and `v`, which
  are declared by a *different* quote (the outer one), and that works.
  After the hygiene paragraph ("names a quote declares are fresh"), a
  reader would expect it not to. Explain the rule: one invocation's quotes
  share a context.
- **IMPROVE** The lint example uses half a dozen unexplained APIs
  (`lint.decls`, `lint.has_tag`, `ast.node(x).const_decl`, `lint.loc`,
  `diag.report`, `ast.join`, `ast.name`), plus an unused `a: *Allocator`.
  It is a big jump from `@show`. Either annotate each line, or shorten the
  chapter by moving lints to an "advanced" appendix next to `std/lint`'s
  docs. Tags and lints are rarely needed by a newcomer.
- **IMPROVE** The macro named `show` clashes with ch7's convention that
  `show` prints an error detail. Rename it to `@dump` or `@trace`.
- **IMPROVE** Motivation: open with the `@check.eq` use case from ch10
  ("you've used macros already; here's how they work") rather than with a
  definition.
- **IMPROVE** Say whether `@twice() { … }` needs the `()`. If it does,
  that's a small LANGUAGE nit.

## 13. Building and profiling

- **IMPROVE (thin)** About 140 lines, and half of the profiling section is
  a placeholder that says the feature is moving. Either merge "build
  modes" and "targets" into ch1 and ch10 and drop the chapter until M7, or
  show today's `#zone`/`--profile-summary` (the tour has `instr.w`) and
  rewrite after M7. As it stands, a reader learns that profiling exists
  and nothing else.
- **IMPROVE** "On a Raspberry Pi 5, … more than 20 times faster" is
  unchecked and will age. Mention the machine and date, or give a
  qualitative statement.
- **IMPROVE** `build_option("target")`: show the three-line `if` it
  describes. It is the only conditional-compilation mechanism, and the
  reader is told about it without seeing it.

## 14. Project: word frequencies

- **FIX** The bullet list says "`count_file` reads through `sys.fs`,
  `read_stream` through a reader", and "Where to go from here" says "test
  `read_stream`". There is no `read_stream`. The function is
  `count_stdin`, and it takes the whole `sys`.
- **FIX** "`main` … gives every other function only the capabilities it
  needs". This is false. `count_file(c, sys, path)` and
  `count_stdin(c, sys)` both take `sys: *System`. That contradicts the
  principle ch1, ch8 and ch9 teach. Change the signatures to
  `count_file(c, f: *fs.Fs, a: *Allocator, path)` and
  `count_stdin(c, r: *io.Reader, a)`. This also makes the
  "write a fake reader" exercise possible.
- **FIX** "`str.decode` … so the loop can step through UTF-8 by hand;
  cutting at ASCII characters keeps every slice on a code point boundary."
  The cuts are *not* only at ASCII characters: the em dash in
  `panic—the` is a separator. Every slice is on a boundary because `pos`
  always advances by whole runes (`size`). Reword.
- **FIX (small)** A stdin error is printed without the `wf: ` prefix that
  file errors get (`main`, the `count_stdin` branch).
- **IMPROVE** `@check.eq(next(&it) == none, true)` is awkward. See
  LANGUAGE (no `@check.none`/`@check.true`).
- **IMPROVE** `top` named its results `(entries, err)` and then declares a
  local `err` and an `err2`. Say why (reuse of a result name, ch3), or drop
  the result names and use `ensures` on positional names.
- **IMPROVE** `str.from_bytes(a, data)` *copies* the file, so the program
  holds it twice. A sentence on why (or a `str.view_bytes` alternative, if
  that is what `view_bytes` is) would teach ownership.
- **IMPROVE** "What the checks caught" is the best section of the
  tutorial. Keep it, and add the one-line fix: "had the trap shown the
  caller, this would have pointed at `add`" (NOTES item 3).
- **IMPROVE** Exercises exist only here. Expand the list slightly
  (`-i`, a custom sort, a fake reader once `count_stdin` takes a reader,
  JSON output with `fmt`).

---

## Cross-cutting

- **IMPROVE (exercises)** There are no exercises before ch14. Two or three
  per chapter would turn reading into learning. Examples:
  - ch2: FizzBuzz without `%` on ints, with a `switch`;
  - ch3: add `ensures` to a `gcd`;
  - ch4: a shape union with `area`;
  - ch5: reverse the words of a string with a Builder;
  - ch6: break `arena.w` in a new way and predict the trap;
  - ch7: add a detail to `parse_point` for "too large";
  - ch8: a fake `Clock`;
  - ch10: an OOM sweep for `roman`.
- **IMPROVE (summaries)** End each chapter with a 3–5-bullet "In short" or
  "Coming from C/Go/Rust/Zig" box. The comparisons are scattered; one per
  chapter would help most readers.
- **IMPROVE (coverage)**
  - `std/map` gets no introduction before ch14, where it arrives with a
    hash parameter (`map.STRING`).
  - `list` is shown only through `push/count/get/items`.
  - There is no word on sorting before ch14.
  - Reading lines with `bufio` gets one sentence.
  - Converting a number to a string (`fmt.sprint`) is never shown.
  - Width and precision wrappers (`fmt.pad/hex/fixed`) appear once.
  - Parallel loops (`parallel(pool) for … reduce(+)`, tour `par.w`) and
    `std/thread` are not mentioned at all.
  - `distinct` types, `switch` on `any`, `unsafe`/`#foreign` and
    `#embed` are missing. These can be a "what this tutorial left out"
    list at the end of ch14 with links to the tour and the spec.
  - Suggestion: add a short ch "Collections" (list, map, sort) between ch6
    and ch7. These are the everyday tools, and ch14 currently introduces
    them all at once.
- **IMPROVE (prose)** Generally clear and tight. Filler to cut:
  - ch1's "How to read" section;
  - ch13's "(The transcripts … not run …)", which belongs in the README;
  - duplicated `old()` text;
  - ch6 implementation detail on headers and the frame region;
  - README maintainer notes.

---

## LANGUAGE (design feedback)

1. **No shadowing plus same-block-only reuse leads to `err2`, `cerr`,
   `terr`.** An `err` in the function scope can't be redeclared in an
   inner block, so every nested call needs a new name or a prior `=`
   assignment. From ch14 `main`:
   ```w
   opts, err := parse_args(sys.args[1..])
   …
   if len(opts.files) == 0 {
       cerr, d := count_stdin(&c, sys)      // 'err' would be E0304
   …
   top, terr := words.top(&c, sys.alloc, opts.top)
   ```
   (`terr` is at function level and could have been `err`, but the authors
   avoided it, which shows the rule is hard to remember.) Consider exempting
   `Error` (and detail) variables, or allowing redeclaration in inner
   blocks for `:=` with at least one new name.
2. **`_ = ` on nearly every output line.** Almost every print in the
   tutorial looks like this:
   ```w
   _ = fmt.print(sys.stdout, "%: ", s)
   _ = show(sys.stdout, err, d)
   _ = fmt.print(sys.stdout, "\n")
   ```
   Consider a sticky-error writer (as in `bufio`: prints return nothing and
   you check once at `flush`), or a `fmt.println` for stdout/stderr whose
   errors are deliberately ignored. The `_ =` rule is right for real
   errors, but writing to a terminal is where it is noisiest and least
   useful.
3. **Error propagation boilerplate.** `if err != ok { return _, err }`
   follows almost every call, for example in `word_lengths` (ch6):
   ```w
   err := list.push(&lengths, n)
   if err != ok { return _, err }
   ```
   Ch7 defends this. A `try f()` / `f()?` that returns `_, err` (keeping
   the detail rules) would remove a third of the error lines without
   hiding control flow. At least consider `if err := f(); err != ok`
   scoping, so that `err` doesn't pollute the function scope (which is
   what causes item 1).
4. **No guard-unwrap.** From ch7 `layers.w`:
   ```w
   comma := 0
   if at := str.find(s, ",") {
       comma = at
   } else {
       return _, NoComma, .no_comma
   }
   ```
   A form such as `at := str.find(s, ",") else { return … }` (Zig's
   `orelse`, Swift's `guard let`, Rust's `let … else`) would bind the
   value in the enclosing scope.
5. **`fmt` can't print enums, structs, optionals or arrays.**
   `fmt.print(w, "% % % %", Suit.hearts, P.{x=1}, o, [_]int.{1,2})`
   prints `<main.Suit> <main.P> <?i64> <[2]i64>` (enumprint.w). Ch12 works
   around it with `@enums.to_string(Suit, suit_name)`. `write_any` could
   use `type_info` for enum member names, struct fields, `none`/value and
   arrays (NOTES item 4).
6. **`for v, i` vs Go's `for i, v`.** The Go order compiles and silently
   swaps the meaning when both are `int` (forgo.w). Consider a lint, a
   different spelling for the index (`for v in xs with i`), or the Go
   order.
7. **E0516 doesn't name the missing case.** `missing.w` reports
   `the switch is not exhaustive and has no else clause` without saying
   that `.mul` is missing. List the uncovered members or variants.
8. **E0608 doesn't explain itself for `fmt.print`.** A placeholder-count
   typo (`fmt.print(w, "% %\n", 1)`) reports `error[E0608]: the call's
   comptime-known arguments violate a requires clause of the callee`,
   without the clause or the format. Show the violated clause as a
   `condition:` line, as the runtime trap does, and give `fmt.print` a
   clause whose text reads well (`placeholders(format) == len(args)`).
9. **Traps inside std have no user call site** (ch14,
   `trap: stale … at std/map/map.w:61:28 in std/map.hash_string`). Add a
   `called from` line with the innermost non-std frame, as leak reports do
   (NOTES item 3).
10. **Allocator wrappers take two steps and three names.**
    ```w
    ar := mem.arena(sys.alloc, 4096)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)
    … word_lengths(&a, line)
    ```
    And in ch14:
    ```w
    f := testing.failing(sys.alloc, n)
    a := testing.failing_allocator(&f)
    c := counter(&a)
    ```
    The state and its `Allocator` view must both be locals that stay
    alive. If the state embedded its `Allocator` (`&ar.allocator`), or the
    constructor returned something usable directly, one name would go.
11. **No method or UFCS sugar, no indexing on `List`.**
    ```w
    list.get(&squares, list.count(&squares) - 1)
    list.items(&c.entries)[i].count += 1
    ```
    Plain functions are a fine principle, but every container operation
    spells the module, an `&` and the container twice. Even
    `list.last(&l)` would help. `xs.len`-style UFCS (`l.count()` meaning
    `list.count(&l)`) would remove most of it while keeping "a call is one
    name lookup".
12. **`map.Map(string, int, map.STRING)`.** The hash function is spelled
    in the type and again in `map.init(string, int, map.STRING, a)`, even
    for the commonest key type. A default for `string` and integer keys
    (computed from `type_info`) would shorten every map declaration.
13. **The detail is an extra, optional result.** `n, err, d := parse_uint(s)`
    binds one more result than the signature lists, and `n, err :=` binds
    one fewer. It is clever and cheap, but a reader can't tell from a call
    site whether `d` is a detail or a real third result. Consider marking
    it (`n, err ! d := …` or similar), or at least have tools show it.
14. **Field count is `unwrap(type_info(t).record)`.** It is obscure, and
    "record" is not a word the language otherwise uses (it says
    `struct`). A `field_count(T)` builtin (and `member_count` and so on),
    or naming the variant `.struct_type`, would read better.
15. **`$T: type` vs `t: type` differ silently.** Dropping the `$` makes
    the whole function compile-time-only (`padding` in ch11), with no
    marker at the declaration. A visible marker (`#comptime fn`, or a
    required `#run` at the declaration) would make the distinction
    explicit.
16. **Imports are shared across a module's files.** `words_test.w` uses
    `mem` and `list` without importing them, and "importing them again
    would be an error". A file's dependencies can't be read from the
    file, which is the opposite of Go. Allowing a repeat import of the
    same path (same binding, same module) would cost nothing and keep
    files self-describing.
17. **`std/check` lacks `@check.none`, `@check.some` and `@check.true`.**
    From ch14:
    ```w
    @check.eq(next(&it) == none, true)
    ```
18. **`@check.table` rows repeat the fixture.**
    ```w
    @check.table(expect,
        .{ sys.alloc, 4, "IV" },
        .{ sys.alloc, 9, "IX" }, …)
    ```
    A way to bind fixed leading arguments would help.
19. **Builder clean-up boilerplate.** Each fallible `append` needs its
    own release:
    ```w
    err := str.append_rune(&b, unicode.to_lower(r))
    if err != ok {
        str.builder_release(&b)
        return _, err
    }
    ```
    The same pattern appears in `roman` and `lower`. Options:
    - a builder with a sticky error, checked at `finish`, which would
      also fix item 2 for `fmt.append`;
    - making `defer str.builder_release(&b)` safe after `finish`.

    There is also no Unicode lower-casing of strings in `str`
    (`to_lower_ascii` only), so ch14 writes `lower` by hand.
20. **`rune` has no arithmetic.** `c - '0'` with `c: rune` is E0446
    (rune2.w), while `cast(int, c) - '0'` works. That is defensible, but the
    tutorial's own code got it wrong in the verbose direction
    (`cast(int, cast(u32, c) - '0')`), which suggests the rule isn't
    obvious. Consider allowing `rune - rune -> int`, or say "runes are not
    numbers" in the diagnostic.
21. **Generic std error messages.** `str.parse_int` on `"8O"` gives
    `byte 1: invalid data`. "invalid data" is the shared `core.InvalidData`
    text. Parser errors may deserve a specific message, or a detail field
    `expected` ("a digit").
22. **Reporting only the first error per unit.** This is fine for
    cascades, but a reader coming from Go or Rust will be surprised to
    fix one error per function per compile. Consider continuing after
    errors that can't cascade (for example, E0501, E0502).
