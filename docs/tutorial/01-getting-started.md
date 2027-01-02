# 1. Getting started

This chapter gets a W program running and introduces the one idea you
meet on the first line of every W program: a program receives its
powers, it doesn't reach for them.

## Building w1

W's compiler is called **w1**. It is written in W, and a C89 translation
of it is committed in the repository, so all you need is a C compiler.
From the root of the repository:

```console
$ make bootstrap
```

`build/bin/w1` finds the standard library in `std/` next to it. If you
copy the binary elsewhere, point it at the library with `W_STD=/path/to/std`
or `--std DIR`. The rest of this tutorial writes plain `w1`: put
`build/bin` on your `PATH`, or type the path. `w1 --help` says how to
use it (run without arguments, w1 writes the same to standard error and
fails):

<!-- output: 01-getting-started/usage.out -->
```console
$ w1 --help
usage: w1 <command> [flags] <dir|file.w> [args...]

commands:
  check   check a program
  run     check and run main
  test    run the tests
  build   build an executable (--target=c: a C file)

lints (check, run, test, build):
  --lint=on|off|deny  run the lints the sources enable (#lint), run none,
                      or make their reports errors
  --lint-add=EXPR     also run the lint EXPR on every module of the project,
                      e.g. lint.switch_else: every else of a switch on an
                      enum or union, with the members it covers

debugging: expand, lex, parse, dump-ast, dump-ir
$ w1 2> /dev/null
[exit status 2]
```

The `[exit status 2]` line is not output: the transcripts in this
tutorial show the exit status this way whenever it is not 0.

The commands you will use most:

| command | what it does |
|---|---|
| `w1 run prog.w [args…]` | check the program, then run it in w1's interpreter |
| `w1 check prog.w` | only check it: parse, resolve names, check types and contracts |
| `w1 test prog.w` | run the program's `test` blocks (chapter 11) |
| `w1 build -o prog prog.w` | compile it to an executable with the C compiler (chapter 14) |

A program is a single `.w` file or a directory of them (chapter 10).

## Hello, world

<!-- example: 01-getting-started/hello.w -->
```w
io :: import "std/io"

main :: fn(sys: *System) -> int {
    err := io.write_str(sys.stdout, "hello, world\n")
    if err != ok {
        return 1
    }
    return 0
}
```

<!-- output: 01-getting-started/hello.out -->
```console
$ w1 run hello.w
hello, world
```

Line by line:

- `io :: import "std/io"` binds the module `std/io` to the name `io`.
  `name :: value` declares a **constant**, and in W almost everything
  is one: modules, functions, types and errors are all declared this way.
- `main :: fn(sys: *System) -> int { … }` is a constant too, whose value
  is a function. Every program's entry point has exactly this signature.
- `err := io.write_str(…)` declares a variable `err` and infers its type,
  `Error`, from the call.
- `ok` is the error value that means "no error". `main`'s result is the
  process's exit status.

Semicolons are inserted at the ends of lines, as in Go, so you rarely
write them.

## `sys` is everything the program may do

There is no global `stdout` in W, no ambient heap and no `open` that any
function can call. When the program starts, the runtime builds one
`System`, a struct of **capabilities**, and passes a pointer to it to
`main`. Here it is as `std/core` declares it, without the `pub` markers
and the capabilities that are not implemented yet:

```w
System :: struct {
    args:    []string       // program arguments; args[0] is the program path
    alloc:   *Allocator     // the general-purpose heap
    stdin:   *Reader
    stdout:  *Writer
    stderr:  *Writer
    fs:      *Fs            // files and directories
    clock:   *Clock
    process: *Process       // environment variables
}
```

A function can only do what its parameters let it do. A function that
takes an `*io.Writer` can write to that writer and do nothing else: it
can't open a file, allocate, or read the clock. You can tell from a
signature what a function might touch, and a test can hand a function a
fake writer or a fake file system (chapter 9). This is the design
decision that shapes W's standard library most: **no std function takes
the whole `*System`**; each takes the capabilities it needs.

Here is a program that uses its arguments and both output streams:

<!-- example: 01-getting-started/greet.w -->
```w
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    if len(sys.args) < 2 {
        _ = fmt.print(sys.stderr, "usage: greet NAME...\n")
        return 2
    }
    for name in sys.args[1..] {
        _ = fmt.print(sys.stdout, "hello, %!\n", name)
    }
    return 0
}
```

<!-- output: 01-getting-started/greet.out -->
```console
$ w1 run greet.w Ada Grace
hello, Ada!
hello, Grace!
$ w1 run greet.w
usage: greet NAME...
[exit status 2]
```

`fmt.print` replaces each `%` in its format with the next argument,
formatted according to its type. Unlike C's `printf` and Go's `Printf`
there are no verbs such as `%d` or `%s`: a `%` takes a value of any
type, and width, base and precision come from wrapper functions such as
`fmt.pad` and `fmt.hex` (chapter 10). `fmt` can print a value of any
type: numbers, strings, runes, `bool` and `Error` as you would expect,
an enum as its member name, and optionals, arrays, slices, structs and
unions by their contents, the way you would write them (`none`,
`[1, 2]`, `.{x = 1, y = 2}`, `.circle(2.5)`). Pointers and functions
print as their type in angle brackets (`<*main.Point>`). `%%` writes a
`%`.

`sys.args[1..]` is a *slice* of the
argument list without the program path; `for name in …` loops over it.

## Errors can't be ignored by accident

`fmt.print` returns an `Error`, like every function that can fail. What
does `_ = ` in front of it mean? Leave it out and see:

<!-- example: 01-getting-started/ignored.w -->
```w
io :: import "std/io"

main :: fn(sys: *System) -> int {
    io.write_str(sys.stdout, "hello, world\n")
    return 0
}
```

<!-- output: 01-getting-started/ignored.out -->
```console
$ w1 run ignored.w
ignored.w:4:5: error[E0501]: the call's Error result is ignored (assign it to '_' to discard it)
        io.write_str(sys.stdout, "hello, world\n")
        ^
[exit status 1]
```

A call whose `Error` result is thrown away is a compile error.
Assigning it to `_` discards it on purpose, so the reader can see the
decision. Writing to standard output is the classic case where
ignoring the error is reasonable; most of the time you will check it,
as `hello.w` does. Chapter 7 is about errors.

Diagnostics give the file, line and column, a code such as `E0501` (the
spec's Appendix C lists them all), and the source line with a caret.

Change the examples and run them yourself: that is the fastest way to
learn what the compiler accepts.

## In short

- `w1 run`, `w1 check`, `w1 test` and `w1 build` are the commands.
- `main :: fn(sys: *System) -> int` receives every capability the
  program has; functions get only the ones they are passed.
- `fmt.print(w, "…%…", v)` prints any value at a `%`; there are no
  format verbs.
- An ignored `Error` is a compile error; `_ =` discards one visibly.

## Exercises

1. Write a program that prints how many arguments it got, not
   counting the program path, and that writes a message to standard
   error and exits with status 1 when it got none.
2. In `hello.w`, keep `err := io.write_str(…)` but delete the `if`
   that reads `err`. What does w1 say?

Solutions: [chapter 1](solutions.md#chapter-1).

Next: [2. Values, types and control flow](02-values.md).
