# A tutorial introduction to W

This tutorial teaches W to programmers who already know another
language. Each chapter builds small programs and explains not only what
W does but why it was designed that way; where W differs from C, Go,
Rust or Zig, the text says how. Every example is a file in
[`examples/`](examples/), and every transcript shows what the
repository's compiler really prints, errors and trap reports included:
`make tutorial-check` runs them all.

1. [Getting started](01-getting-started.md): `w1 run`, `main(sys)`,
   printing, errors that can't be ignored
2. [Values, types and control flow](02-values.md): declarations, names,
   no implicit conversions, overflow traps, `if`, `for`, `switch`
3. [Functions and contracts](03-functions.md): multiple results,
   `requires` and `ensures`, `assert` and `audit`, variadics
4. [Structs, enums and unions](04-data.md): pointers, tagged unions and
   exhaustive `switch`, optionals instead of null
5. [Arrays, slices and strings](05-slices.md): views, bounds checks,
   UTF-8 strings and `str.Builder`
6. [Memory](06-memory.md): allocators, `defer`, checked references,
   references to locals, arenas
7. [Errors](07-errors.md): `Error` values, the `else` clause, why not
   exceptions
8. [Error details](08-details.md): saying how a call failed, details
   in layers, forwarding
9. [Capabilities](09-capabilities.md): files, standard input, the
   environment, testing with fakes
10. [Modules and the standard library](10-modules.md): directory
    programs, `pub` and opaque types, collections, the std conventions
11. [Tests](11-tests.md): `test` blocks, `@check`, the leak checker,
    out-of-memory sweeps
12. [Generics and compile-time execution](12-comptime.md): `$T`, type
    functions, constraints, `#run`, `type_info`
13. [Macros: code as data](13-macros.md): quotes, `@m`, hygiene,
    module-scope macros, lints
14. [Building programs and profiling](14-building.md): the C and native
    targets, build modes, `std/prof`
15. [Project: a word-frequency tool](15-project.md): a complete program
    that uses most of the above

Read chapters 1 to 8 in order; after that the chapters are mostly
independent, except that the project (chapter 15) uses nearly
everything. Each chapter ends with a short summary and a few exercises,
whose solutions are in [Solutions to the exercises](solutions.md).

For a one-page overview of the whole language, see
[the Tour](../tour/README.md); for the exact rules, the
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
your `PATH` to do the same. To change the tutorial itself, see
[MAINTAINING.md](MAINTAINING.md).
