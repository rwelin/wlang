# A tutorial introduction to W

This tutorial teaches W to programmers who already know another
language. Each chapter builds small programs and explains not only what
W does but why it was designed that way. Every example is a file in
[`examples/`](examples/), and every transcript shows what the
repository's compiler really prints, errors and trap reports included.

1. [Getting started](01-getting-started.md): `w1 run`, `main(sys)`,
   printing, errors that can't be ignored
2. [Values, types and control flow](02-values.md): declarations, no
   implicit conversions, overflow traps, `if`, `for`, `switch`
3. [Functions and contracts](03-functions.md): multiple results,
   `requires` and `ensures`, `assert` and `audit`, variadics
4. [Structs, enums and unions](04-data.md): pointers, tagged unions and
   exhaustive `switch`, optionals instead of null
5. [Arrays, slices and strings](05-slices.md): views, bounds checks,
   UTF-8 strings and `str.Builder`
6. [Memory](06-memory.md): allocators, `defer`, checked references,
   references to locals, arenas
7. [Errors](07-errors.md): `Error` values, error details, wrapping and
   forwarding
8. [Capabilities](08-capabilities.md): files, standard input, the
   environment, testing with fakes
9. [Modules and the standard library](09-modules.md): directory
   programs, `pub` and opaque types, the std conventions
10. [Tests](10-tests.md): `test` blocks, `@check`, the leak checker
11. [Generics and compile-time execution](11-comptime.md): `$T`, type
    functions, constraints, `#run`, `type_info`
12. [Macros: code as data](12-macros.md): quotes, `@m`, hygiene,
    module-scope macros, lints
13. [Building programs and profiling](13-building.md): the C and native
    targets, build modes, instrumentation
14. [Project: a word-frequency tool](14-project.md): a complete program
    that uses most of the above

The chapters build on each other, but each one can be read alone once
you know the first three. For a one-page overview of the whole
language, see [the Tour](../tour/README.md); for the exact rules, the
[specification](../spec.md); for the library, the
[std reference](../std/README.md).

## Running the examples

Build w1 from the repository root (`make bootstrap`), then run an
example from its directory:

```console
$ cd docs/tutorial/examples/01-getting-started
$ ../../../../build/bin/w1 run hello.w
hello, world
```

The transcripts write the compiler as plain `w1`; put `build/bin` on
your `PATH` to do the same.

## How the tutorial is checked

`make tutorial-check` (part of `make check`) runs
[`check.sh`](check.sh), which takes a few seconds and checks two things:

- **Transcripts.** Each `examples/NN-name/X.out` is a transcript: its
  lines starting with `$ ` are shell commands, and the other lines are
  what they write, standard output and standard error together, with
  `[exit status N]` after a command that exits with N ≠ 0. `check.sh`
  runs each command with w1 in a fresh copy of the chapter's example
  directory and compares. Every `.w` file and program directory of a
  chapter must be run by one of its transcripts.
- **Markdown.** A line `<!-- example: NN-name/X.w -->` must be followed
  by a code block whose content is exactly that file, and
  `<!-- output: NN-name/X.out -->` by the transcript. So the prose can't
  show code or output that differs from what the compiler does.

After changing an example, or the compiler, run
`sh docs/tutorial/check.sh --update`: it rewrites the transcripts (only
the command lines are input) and the blocks in the Markdown, so that
`git diff` shows what changed. To add an example, write the `.w` file
and a `.out` file with its command lines, add the two markers with empty
code blocks to the chapter, and run `--update`. Only interpreter
commands belong in transcripts, to keep the check fast; chapter 13
shows builds with the C and native targets in blocks that are not
checked.

Chapter 13's section on instrumentation is marked
`<!-- update after M7 -->`: it is to be rewritten for `std/prof` once
that lands.
