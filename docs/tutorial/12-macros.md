# 12. Macros: code as data

A **macro** in W is an ordinary function that takes code and returns
code, run by the compiler. There is no separate macro language: you
build code with quotes and with `std/ast`, using everything from the
last chapter. And there is nothing hidden: every expansion is marked by
an `@` at the place it happens.

## Quotes and invocations

<!-- example: 12-macros/basics.w -->
```w
ast :: import "std/ast"
fmt :: import "std/fmt"

// A macro is an ordinary function from code to code.
// @show(w, e) prints the source text of e and its value.
show :: fn(w: code, e: code) -> code {
    return #quote {
        _ = fmt.print($(w), "% = %\n", $(ast.format(e)), $(e))
    }
}

// The block after an invocation is its last code argument.
twice :: fn(body: code) -> code {
    return ast.concat(body, body)
}

// Names a quote declares are hygienic: this tmp is not the caller's.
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
    @show(out, x * 7)
    @show(out, x > 5 && x % 2 == 0)
    @twice() {
        x += 1
    }
    @show(out, x)
    tmp, y := 1, 2
    @swap(tmp, y)
    @show(out, tmp)
    @show(out, y)
    return 0
}
```

<!-- output: 12-macros/basics.out -->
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
- `@show(out, x * 7)` calls `show` **at compile time** with the
  *syntax* of its arguments, and splices the code it returns in place
  of the invocation. `ast.format(e)` turns code back into text, which is
  how `@show` can print the expression it was given.
- A block after an invocation is passed as one more code argument:
  `@twice() { … }`. `std/ast` builds and combines code: `ast.concat`
  joins two lists of statements.

Names are **hygienic**. A name written in a quote means what it means
where the macro is defined: `fmt` in `show`'s quote is `show`'s import,
even in a module that has never imported `std/fmt`, and the `tmp` that
`swap` declares is a fresh variable, not the caller's `tmp`. So a macro
can't capture your variables by accident, and you can't break a macro
by naming a variable the way it names one.

Notice what a macro can do that a function can't: `@show` sees the
expression, not only its value. `std/check` (chapter 10) is built on
exactly that.

A macro's argument is code, and code that is spliced twice runs twice:
`@twice` relies on it, and a macro that should evaluate an argument once
stores it in a variable first, as `swap` does.

## Macros that declare things

An invocation at module scope returns **declarations**. That is how W
generates code from a type, which other languages do with derive
attributes or code generators:

<!-- example: 12-macros/derive.w -->
```w
ast   :: import "std/ast"
enums :: import "std/enums"
fmt   :: import "std/fmt"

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
    for i in 0..unwrap(type_info(T).record) {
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

<!-- output: 12-macros/derive.out -->
```console
$ w1 run derive.w
main.Score player=Ada points=42 won=true
hearts
spades
```

- `@enums.to_string(Suit, suit_name)` is a standard macro: it declares
  a function named by its second argument that returns the name of an
  enum member. `std/enums`, `std/derive` (equality and hashing),
  `std/flags` and `std/soa` all work this way, and declare exactly the
  names you write at the invocation, so a reader can find them.
- `printer` is our own. It loops over the fields of `T` with
  `type_info` and `field_info`, exactly as in chapter 11, and builds one
  statement per field. `v.$(f.name)` is a field selection whose name is
  computed. The generated function is an ordinary declaration: checked
  like hand-written code, and callable from anywhere in the module.

Errors and traps in generated code are reported at the `@` that
generated it, so a mistake in a macro's output is found at the
invocation you wrote.

## Lints

A **lint** is a W function that reads the *checked* program and reports
problems. It runs at compile time, after the program has checked
without errors, and its reports are warnings unless you ask for errors:

<!-- example: 12-macros/lint.w -->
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

<!-- output: 12-macros/lint.out -->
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
- `#lint must_be_pure` enables the lint for this module. Its `run` gets
  a `lint.View` whose queries answer with the checker's results: the
  module's declarations, the type of an expression, what a name refers
  to, the tags of a declaration, and here, whether a function is pure.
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

Next: [13. Building programs and profiling](13-building.md).
