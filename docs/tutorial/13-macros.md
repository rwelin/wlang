# 13. Macros: code as data

You have used macros already: `@check.eq(a, b)` in chapter 11 printed
the *source* of its operands when a check failed, which no function
could do. This chapter shows how that works.

A **macro** in W is an ordinary function that takes code and returns
code, run by the compiler. There is no separate macro language: you
build code with quotes and with `std/ast`, using everything from the
last chapter. And there is nothing hidden: every expansion is marked by
an `@` at the place it happens.

## Quotes and invocations

<!-- example: 13-macros/basics.w -->
```w
ast :: import "std/ast"
fmt :: import "std/fmt"

// A macro is an ordinary function from code to code.
// @dump(w, e) prints the source text of e and its value.
dump :: fn(w: code, e: code) -> code {
    return #quote {
        _ = fmt.print($(w), "% = %\n", $(ast.format(e)), $(e))
    }
}

// The block after an invocation is its last code argument.
twice :: fn(body: code) -> code {
    return ast.concat(body, body)
}

// Names a quote declares are hygienic: this tmp is not the caller's.
// Each argument is spliced twice, so it should be a plain variable.
swap :: fn(a: code, b: code) -> code {
    return #quote {
        tmp := $(a)
        $(a) = $(b)
        $(b) = tmp
    }
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    x := 6
    @dump(out, x * 7)
    @dump(out, x > 5 && x % 2 == 0)
    @twice() {
        x += 1
    }
    @dump(out, x)
    tmp, y := 1, 2
    @swap(tmp, y)
    @dump(out, tmp)
    @dump(out, y)
    return 0
}
```

<!-- output: 13-macros/basics.out -->
```console
$ w1 run basics.w
x * 7 = 42
x > 5 && x % 2 == 0 = true
x = 8
tmp = 2
y = 1
```

- `code` is the type of syntax trees. A function whose parameters are
  `code` can be invoked as a macro.
- `#quote { … }` (statements) and `#quote(e)` (an expression) write
  code. Inside a quote, `$(x)` inserts a value: a piece of code, or a
  string, a number or a type, which becomes a literal or a name.
- `@dump(out, x * 7)` calls `dump` **at compile time** with the
  *syntax* of its arguments, and splices the code it returns in place
  of the invocation. `ast.format(e)` turns code back into text, which is
  how `@dump` can print the expression it was given.
- A block after an invocation is passed as one more code argument:
  `@twice() { … }`. The parentheses are required even when the block
  is the only argument. `std/ast` builds and combines code: `ast.concat`
  joins two lists of statements.

Names are **hygienic**. A name written in a quote means what it means
where the macro is defined: `fmt` in `dump`'s quote is `dump`'s import,
even in a module that has never imported `std/fmt`, and the `tmp` that
`swap` declares is a fresh variable, not the caller's `tmp`. So a macro
can't capture your variables by accident, and you can't break a macro
by naming a variable the way it names one.

Notice what a macro can do that a function can't: `@dump` sees the
expression, not only its value. `std/check` (chapter 11) is built on
exactly that.

A macro's argument is code, and code that is spliced twice runs twice.
`@twice` relies on it; `swap` splices each argument twice (`tmp := $(a)`
and `$(a) = $(b)`), which is fine for plain variables, but
`@swap(xs[next(&i)], y)` would call `next` twice and swap the wrong
element. A macro that takes a *value* should store it in a variable
once and use the variable; an argument that is a *place*, as in `swap`,
can't be stored, so document that it is evaluated more than once.

## Macros that declare things

An invocation at module scope returns **declarations**. That is how W
generates code from a type, which other languages do with derive
attributes or code generators:

<!-- example: 13-macros/derive.w -->
```w
ast   :: import "std/ast"
enums :: import "std/enums"
fmt   :: import "std/fmt"
meta  :: import "std/meta"

Suit :: enum { clubs; diamonds; hearts; spades }

// A standard macro at module scope: it declares the function you name.
@enums.to_string(Suit, suit_name)

Score :: struct {
    player: string
    points: int
    won:    bool
}

// Your own: @printer(T, name) declares a function that prints each field.
printer :: fn($T: type, name: code) -> code {
    body := ast.list()
    for i in 0..meta.field_count(T) {
        f := field_info(T, i)
        body = ast.concat(body, #quote {
            _ = fmt.print(w, " %=%", $(f.name), v.$(f.name))
        })
    }
    return #quote {
        $(name) :: fn(w: *fmt.Writer, v: $(T)) {
            _ = fmt.print(w, "%", $(type_name(T)))
            $(body)
            _ = fmt.print(w, "\n")
        }
    }
}

@printer(Score, print_score)

main :: fn(sys: *System) -> int {
    print_score(sys.stdout, .{ player = "Ada", points = 42, won = true })
    for s in [_]Suit.{ .hearts, .spades } {
        _ = fmt.print(sys.stdout, "%\n", suit_name(s))
    }
    return 0
}
```

<!-- output: 13-macros/derive.out -->
```console
$ w1 run derive.w
main.Score player=Ada points=42 won=true
hearts
spades
```

- `@enums.to_string(Suit, suit_name)` is a standard macro: it declares
  a function named by its second argument that returns the name of an
  enum member (`fmt.print` writes the name by itself; the function gives
  it to you as a `string`). `std/enums`, `std/derive` (equality and hashing),
  `std/flags` and `std/soa` all work this way, and declare exactly the
  names you write at the invocation, so a reader can find them.
- `printer` is our own. It loops over the fields of `T` with
  `type_info` and `field_info`, exactly as in chapter 12, and builds one
  statement per field. `v.$(f.name)` is a field selection whose name is
  computed.
- The per-field quote uses `w` and `v`, which the outer quote declares.
  That works because hygiene separates *invocations*, not quotes: all
  the quotes one invocation produces share a context, so their names
  meet, while the names of two different invocations, or of the
  invocation and its caller, never do. The generated function is an ordinary declaration: checked
  like hand-written code, and callable from anywhere in the module.

Errors and traps in generated code are reported at the `@` that
generated it, so a mistake in a macro's output is found at the
invocation you wrote.

## Lints

A **lint** is a W function that reads the *checked* program and reports
problems. It runs at compile time, after the program has checked
without errors, and its reports are warnings unless you ask for errors:

<!-- example: 13-macros/lint.w -->
```w
ast  :: import "std/ast"
diag :: import "std/diag"
fmt  :: import "std/fmt"
lint :: import "std/lint"

// A tag type, and a lint: every function tagged Pure must be pure.
Pure :: struct {}
NotPure :: error "a function tagged Pure has effects"

must_be_pure :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if lint.has_tag(v, x, Pure) && !lint.is_pure(v, x) {
            c := unwrap(ast.node(x).const_decl)
            diag.report(d, NotPure, lint.loc(v, c.name), ast.join(ast.name(c.name), " is not pure"))
        }
    }
}

#lint must_be_pure

#tag Pure.{}
area :: fn(w: int, h: int) -> int {
    return w * h
}

#tag Pure.{}
logged_area :: fn(out: *fmt.Writer, w: int, h: int) -> int {
    _ = fmt.print(out, "area of % x %\n", w, h)
    return w * h
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", area(2, 3) + logged_area(sys.stdout, 4, 5))
    return 0
}
```

<!-- output: 13-macros/lint.out -->
```console
$ w1 run lint.w
lint.w:29:1: warning[main.NotPure]: logged_area is not pure
    logged_area :: fn(out: *fmt.Writer, w: int, h: int) -> int {
    ^
area of 4 x 5
26
$ w1 run --lint=deny lint.w
lint.w:29:1: error[main.NotPure]: logged_area is not pure
    logged_area :: fn(out: *fmt.Writer, w: int, h: int) -> int {
    ^
[exit status 1]
```

- `#tag Pure.{}` attaches a constant to the declaration after it. Tags
  do nothing by themselves; macros and lints read them.
- `#lint must_be_pure` enables the lint for this module. A `lint.Lint`
  is a struct with a `run` function, which every lint has the same
  signature for: a `lint.View` of the checked module, an allocator for
  scratch memory (unused here) and a `diag.Sink` to report to.
- The `View`'s queries answer with the checker's results: the module's
  declarations (`lint.decls`), the tags of a declaration
  (`lint.has_tag`), whether a function is pure (`lint.is_pure`), and
  also the type of an expression and what a name refers to.
- `ast.node(x)` looks at the syntax of declaration `x`;
  `.const_decl` selects the variant for `name :: value`, whose `name`
  is the declared identifier. `lint.loc` gives its source position,
  and `diag.report` reports the error `NotPure` there with a message
  that `ast.join` builds from the name.
- With `--lint=deny`, or with `#lint lint.deny(must_be_pure)`, the
  reports are errors and the program doesn't run. `std/lint` has two
  ready-made lints: `lint.discarded_errors` reports every `_` that
  discards an `Error` in the module's tests (a test should check the
  errors it gets), and `lint.documented` every `pub` declaration without
  a doc comment.

Lints are how a project adds its own rules without changing the
compiler: "no allocation in this module", "every handler is tagged
with a route", "this function stays pure". They are W code, so they are
tested and reviewed like the rest of the program.

A lint can also run for a single command, on every module of your
project, without a `#lint` line: `--lint-add=EXPR` (on `check`, `run`,
`test` and `build`) takes a W expression, evaluated at compile time as
if it were written in your root module. A std module can be named there
without an import, so `lint.switch_else` works in any program. That lint
looks for a risk that the compiler cannot see: an `else` in a switch on
an enum or union takes every member the cases don't list, including the
ones you add later, so the exhaustiveness check (chapter 4) no longer
tells you about them:

<!-- example: 13-macros/switch_else.w -->
```w
fmt  :: import "std/fmt"
lint :: import "std/lint"

Shape :: union { circle: f64; square: f64; triangle: f64 }

corners :: fn(s: Shape) -> int {
    switch s {
    case .square: return 4
    else: return 0
    }
}

round :: fn(s: Shape) -> bool {
    switch s {
    case .circle: return true
    #tag lint.intended_else
    else: return false
    }
}

main :: fn(sys: *System) -> int {
    t := Shape.triangle(2.0)
    _ = fmt.print(sys.stdout, "% %\n", corners(t), round(t))
    return 0
}
```

<!-- output: 13-macros/switch_else.out -->
```console
$ w1 run switch_else.w
0 false
$ w1 run --lint-add=lint.switch_else switch_else.w
switch_else.w:9:5: warning[std/lint.SwitchElse]: the else of this switch on main.Shape covers .circle, .triangle (list them, or tag the else: #tag lint.intended_else)
        else: return 0
        ^
0 false
$ w1 check --lint-add='lint.switch_else_of(Shape)' switch_else.w
switch_else.w:9:5: warning[std/lint.SwitchElse]: the else of this switch on main.Shape covers .circle, .triangle (list them, or tag the else: #tag lint.intended_else)
        else: return 0
        ^
```

- Each report names the members the `else` covers. Here `corners`
  returns 0 for a triangle, which is probably a bug the `else` hid.
- `#tag lint.intended_else` on the line before `else:` says that the
  `else` is meant to take everything else: neither lint reports it.
- `lint.switch_else_of(Shape)` reports only the switches on `Shape`:
  run it after adding a variant to see every `else` that now takes it.
  `--lint-add='lint.deny(lint.switch_else)'` makes the reports errors.
- std's own modules are not linted: only your project's.

## When a macro goes wrong

An error in code that a macro wrote is reported at the invocation,
because that is the place in your program that you can change. The
notes under the source line say which part of the macro wrote the code,
and through which invocations it got there:

<!-- example: 13-macros/wrong.w -->
```w
fmt :: import "std/fmt"

// Two mistakes: the quote adds a string to a number, and it uses
// sys, which is not a name where the macro is defined.
report :: fn(e: code) -> code {
    return #quote(fmt.print(sys.stdout, "%\n", "result: " + $(e)))
}

first :: fn(sys: *System) {
    _ = @report(6 * 7)
}

main :: fn(sys: *System) -> int {
    first(sys)
    return 0
}
```

<!-- output: 13-macros/wrong.out -->
```console
$ w1 check wrong.w
wrong.w:10:9: error[E0301]: undefined name 'sys' (written in a quote of module main, so it resolves in the code the quote wrote and in that module, not at the invocation; pass the name as an argument, or make it with ast.ident)
        _ = @report(6 * 7)
            ^
  written by the quote at wrong.w:6:29
  in the expansion of @report at wrong.w:10:9
[exit status 1]
$ w1 check --explain-expansion wrong.w
wrong.w:10:9: error[E0301]: undefined name 'sys' (written in a quote of module main, so it resolves in the code the quote wrote and in that module, not at the invocation; pass the name as an argument, or make it with ast.ident)
        _ = @report(6 * 7)
            ^
  written by the quote at wrong.w:6:29
  in the expansion of @report at wrong.w:10:9
  the code of the expansion of @report at wrong.w:10:9:
    fmt.print(sys.stdout, "%\n", "result: " + 6 * 7)
              ^^^^^^^^^^
[exit status 1]
```

Read the notes from the top:

```
wrong.w:10:9: error[E0301]: ...           where: the invocation in your code
  written by the quote at wrong.w:6:29    what: the token the quote wrote
  in the expansion of @report at ...      how: the invocations, innermost first
  the code of the expansion of @report    (--explain-expansion) the code it
    fmt.print(sys.stdout, ...)            made, with ^ under the construct
              ^^^^^^^^^^
```

The message explains the mistake: `sys` in the quote means `sys` where
`report` is defined, and there is none (hygiene, above). The fix is to
pass the writer as an argument. With that fixed, the checker would
report the second mistake, `"result: " + 42`, in the same way. `w1
expand` shows what each invocation turns into, without running the
program:

<!-- example: 13-macros/right.w -->
```w
fmt :: import "std/fmt"

// Fixed: the writer is an argument, and the value is a separate
// argument of print.
report :: fn(out: code, e: code) -> code {
    return #quote(fmt.print($(out), "result: %\n", $(e)))
}

main :: fn(sys: *System) -> int {
    _ = @report(sys.stdout, 6 * 7)
    return 0
}
```

<!-- output: 13-macros/right.out -->
```console
$ w1 expand right.w
@report at right.w:10:9:
  fmt.print(sys.stdout, "result: %\n", 6 * 7)
$ w1 run right.w
result: 42
```

More tools for macros and lints:

- A macro that fails on purpose returns an error: the diagnostic names
  the macro and the error, `@enums.to_string failed:
  std/enums.NotAnEnum (the type is not an enum type): main.Point`.
- `w1 expand --at 10:9 right.w` shows one invocation and the ones nested
  in it, and `--depth N` limits the nesting.
- `w1 check --trace-ct` prints a line for each compile-time evaluation:
  which macro or `#run`, where, and how many steps it took.
- `w1 check --lint-trace=must_be_pure` prints each question a lint asks
  its `View`, with the answer, and each report it makes.
- A trap at run time in code a macro wrote ends with the same `in the
  expansion of` lines.

## In short

- A macro is a function from `code` to `code`, invoked with `@`.
- `#quote` writes code and `$(x)` splices into it.
- Names are hygienic per invocation: a macro's names never meet the
  caller's.
- A spliced argument runs as often as it is spliced: store values once.
- Module-scope macros declare code from types; lints check the program
  with the checker's results.
- `--lint-add=EXPR` runs a lint on the whole project for one command;
  `lint.switch_else` finds the `else`s that would hide a new member.

## Exercises

1. Write `@unless(cond) { body }`.
2. Write `@square(w, e)`, which prints `e` and `e * e`, evaluating `e`
   only once. Check it with an argument that counts its calls.

Solutions: [chapter 13](solutions.md#chapter-13).

Next: [14. Building programs and profiling](14-building.md).
