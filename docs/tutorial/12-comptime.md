# 12. Generics and compile-time execution

In W, types are values that the compiler computes with, and any
function can run while the program compiles. Generics are built from
that one idea: a generic function takes some arguments at compile time,
a generic type is a function that returns a type, and a constraint is an
ordinary `requires` clause evaluated by the compiler. So where Rust
writes a trait bound and Go a type-set constraint, W writes a
`requires` on the `$` parameters, in ordinary W.

## Generic functions and types

<!-- example: 12-comptime/generic.w -->
```w
fmt :: import "std/fmt"

// $T is bound by matching the argument's type against []$T.
largest :: fn(xs: []$T) -> T
    requires len(xs) > 0
    requires type_info(T).integer != none || type_info(T).float != none
{
    best := xs[0]
    for x in xs {
        if x > best { best = x }
    }
    return best
}

// A type function: called with a type and a size, it returns a new type.
Stack :: fn($T: type, $N: int) -> type
    requires N > 0
{
    return struct {
        items: [N]T
        count: int
    }
}

push :: fn(s: *Stack($T, $N), v: T)
    requires s.count < N
{
    s.items[s.count] = v
    s.count += 1
}

pop :: fn(s: *Stack($T, $N)) -> T
    requires s.count > 0
{
    s.count -= 1
    return s.items[s.count]
}

main :: fn(sys: *System) -> int {
    ints := [_]int.{ 3, 41, 7 }
    floats := [_]f64.{ 0.5, -2.0 }
    _ = fmt.print(sys.stdout, "% %\n", largest(ints[..]), largest(floats[..]))

    s : Stack(string, 2)
    push(&s, "first")
    push(&s, "second")
    _ = fmt.print(sys.stdout, "% then %\n", pop(&s), pop(&s))
    _ = fmt.print(sys.stdout, "% has % bytes\n", type_name(Stack(string, 2)), size_of(Stack(string, 2)))
    push(&s, "a")
    push(&s, "b")
    push(&s, "c")
    return 0
}
```

<!-- output: 12-comptime/generic.out -->
```console
$ w1 run generic.w
41 0.5
second then first
main.Stack(string, 2) has 56 bytes
trap: requires: precondition failed
  at generic.w:26:14 in main.push(string, 2)
  condition: s.count < N
  called from generic.w:51:5
[exit status 134]
```

- A parameter written with `$` is a **compile-time parameter**. In
  `largest(xs: []$T)`, `$T` is bound by matching the argument's type
  against the pattern `[]$T`: for `ints[..]` it is `int`. A `$`
  parameter can also be passed explicitly, as in `Stack(string, 2)`, or
  sit in a result type and be bound from the type the result is stored
  into: `mem.make(a, n)` returns `([]$T, Error)`, so `xs: []int` before
  `xs, err := mem.make(a, n)` makes `T` `int`.
- Each distinct set of compile-time arguments makes one **instantiation**,
  checked and compiled separately: here, `largest` for `int` and for
  `f64`. As with Zig's comptime generics and C++ templates, and unlike
  Rust and Go, the body is checked once per instantiation, with the
  actual types; a type error in it is reported for the instantiation
  that has it, at the call that made it.
- `Stack` is a **type function**: an ordinary function whose result is a
  `type`. `Stack(string, 2)` is the type, computed once and cached, and
  `*Stack($T, $N)` is a pattern that binds both. `list.List(T)` and
  `map.Map(K, V, hash)` are written this way.
- `type_name` and `size_of` are builtins that work on any type. The
  trap report names the instantiation that failed:
  `main.push(string, 2)`.

`largest` has two kinds of `requires`. `len(xs) > 0` is checked on each
call. `type_info(T).integer != none || …` mentions only the
compile-time parameter, so it is a **constraint**: the compiler checks
it once per instantiation, and a violation is a compile error at the
call:

<!-- example: 12-comptime/constraint.w -->
```w
largest :: fn(xs: []$T) -> T
    requires len(xs) > 0
    requires type_info(T).integer != none || type_info(T).float != none
{
    best := xs[0]
    for x in xs {
        if x > best { best = x }
    }
    return best
}

main :: fn(sys: *System) -> int {
    names := [_]string.{ "b", "a" }
    s := largest(names[..])
    return 0
}
```

<!-- output: 12-comptime/constraint.out -->
```console
$ w1 check constraint.w
constraint.w:14:10: error[E0607]: the compile-time arguments violate a requires clause of the generic
        s := largest(names[..])
             ^
[exit status 1]
```

W has no traits, interfaces or concepts. A constraint is any condition
you can compute about the types, written in W, and the error points at
the call that doesn't meet it.

## Running code while compiling

The compiler evaluates every constant initialiser, every type
expression, every `$` argument and every `#run e`. It runs real W, with
loops, recursion, arrays and generics, and checks it as thoroughly as
at run time:

<!-- example: 12-comptime/comptime.w -->
```w
fmt :: import "std/fmt"

// An ordinary function: the sieve of Eratosthenes.
sieve :: fn() -> [100]bool {
    composite : [100]bool
    composite[0], composite[1] = true, true
    for i in 2..100 {
        if !composite[i] {
            j := i * i
            while j < 100 {
                composite[j] = true
                j += i
            }
        }
    }
    return composite
}

count_false :: fn(xs: [100]bool) -> int {
    n := 0
    for x in xs {
        if !x { n += 1 }
    }
    return n
}

fib :: fn(n: int) -> int {
    if n < 2 { return n }
    return fib(n - 1) + fib(n - 2)
}

COMPOSITE :: sieve()                    // computed while compiling
PRIMES    :: count_false(COMPOSITE)

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% primes below 100; 97 is prime: %\n", PRIMES, !COMPOSITE[97])
    _ = fmt.print(sys.stdout, "fib(25) = %\n", #run fib(25))
    n := 20
    _ = fmt.print(sys.stdout, "fib(%) = %\n", n, fib(n))        // at run time
    return 0
}
```

<!-- output: 12-comptime/comptime.out -->
```console
$ w1 run comptime.w
25 primes below 100; 97 is prime: true
fib(25) = 75025
fib(20) = 6765
```

`sieve` is an ordinary function, called at compile time for `COMPOSITE`
and nothing else. The program contains only the resulting table. `#run
fib(25)` makes the compiler compute 75025 and put the number in the
program; `fib(n)` with a variable runs when the program does. Values
that cross from compile time into the program are plain data: numbers,
`bool`, runes, enums, errors, strings, function values, and arrays and
structs of these. Pointers and slices can't cross, because they would
point into the compiler's memory.

Because compile-time code is checked, a bug in it is a compile error,
with the compile-time call stack:

<!-- example: 12-comptime/cttrap.w -->
```w
table :: fn(n: int) -> [8]int {
    t : [8]int
    for i in 0..n {
        t[i] = i * i
    }
    return t
}

SQUARES :: table(10)

main :: fn(sys: *System) -> int {
    return SQUARES[3]
}
```

<!-- output: 12-comptime/cttrap.out -->
```console
$ w1 check cttrap.w
cttrap.w:9:12: error[E0901]: compile-time trap: bounds: index 8 out of range for length 8
  at cttrap.w:4:9 in main.table
  called from cttrap.w:9:12
    SQUARES :: table(10)
               ^
[exit status 1]
```

## Looking at types

`type_info(T)` describes a type: it is a union with one variant per kind
of type (`.integer`, `.float`, `.record` for a struct, `.tagged` for a
union, `.pointer`, …), and `field_info(T, i)` describes the `i`th field
of a struct: its name, type and offset. The payload of each variant is
what you need next: for `.integer` the signedness and bits, for
`.pointer` the target type, and for `.record` the number of fields. So
`unwrap(type_info(t).record)` is the field count of a struct `t`
(selecting a variant gives an optional, chapter 4), and traps at
compile time if `t` is not a struct. `std/meta` names it:
`meta.field_count(t)`, with `member_count` for enums and
`variant_count` for unions.

<!-- example: 12-comptime/fields.w -->
```w
fmt  :: import "std/fmt"
meta :: import "std/meta"

Packet :: struct {
    kind:   u8
    length: u32
    flags:  u8
    stamp:  u64
}

// A function with a `type` parameter that is not $ runs only at compile
// time, so it may keep types in variables and loop over a type's fields.
padding :: fn(t: type) -> int {
    used := 0
    for i in 0..meta.field_count(t) {
        used += size_of(field_info(t, i).type)
    }
    return size_of(t) - used
}

largest_field :: fn(t: type) -> string {
    name, size := "", 0
    for i in 0..meta.field_count(t) {
        f := field_info(t, i)
        if size_of(f.type) > size {
            name, size = f.name, size_of(f.type)
        }
    }
    return name
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    _ = fmt.print(out, "% bytes, % of them padding\n", size_of(Packet), #run padding(Packet))
    _ = fmt.print(out, "the largest field is %\n", #run largest_field(Packet))
    _ = fmt.print(out, "stamp is at offset %\n", #run meta.offset_of(Packet, "stamp"))
    f :: field_info(Packet, 1)
    _ = fmt.print(out, "field 1: % % at offset %\n", f.name, type_name(f.type), f.offset)
    return 0
}
```

<!-- output: 12-comptime/fields.out -->
```console
$ w1 run fields.w
24 bytes, 10 of them padding
the largest field is stamp
stamp is at offset 16
field 1: length u32 at offset 4
```

The 10 bytes of padding come from C layout rules: W lays out a struct
exactly as C would lay out the same fields, so the layout is
predictable, and a struct whose fields are all C types (numbers,
`bool`, raw pointers, such structs; not strings, slices or checked
references) can be passed to C functions declared with `#foreign`
(spec §14.12). Ordering the fields from largest to smallest would
bring `Packet` down to 16 bytes.

## `$T: type` and `t: type`

`padding` and `largest_field` take a `type` parameter *without* `$`.
That makes them **compile-time-only** functions: they may store types
in variables and loop over fields, and they can only be called at
compile time, here with `#run`. `std/meta` is written this way:
`offset_of`, `is_c_compatible` and the other helpers there are ordinary
W you can read.

The difference from `largest(xs: []$T)` is one character, and it
matters:

| parameter | the function is | a call |
|---|---|---|
| `$T: type` | generic: one instantiation per type, which runs when the program does | `largest(xs)` anywhere |
| `t: type` | compile-time-only: it runs in the compiler | only where the compiler evaluates: `#run padding(Packet)`, a constant's initialiser, a `$` argument |

Forget the `#run`, and the compiler says so:

<!-- example: 12-comptime/norun.w -->
```w
fmt :: import "std/fmt"

Packet :: struct {
    kind:   u8
    length: u32
}

field_count :: fn(t: type) -> int {
    return unwrap(type_info(t).record)
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% fields\n", field_count(Packet))
    return 0
}
```

<!-- output: 12-comptime/norun.out -->
```console
$ w1 run norun.w
norun.w:13:45: error[E0485]: 'main.field_count' is compile-time-only and cannot be used at run time: its parameter 't' has type 'type' (call it in '#run' or another compile-time position, or make the parameter a '$' parameter)
        _ = fmt.print(sys.stdout, "% fields\n", field_count(Packet))
                                                ^
[exit status 1]
```

Asking questions about types is half of metaprogramming. The other
half is generating code from the answers, which is the next chapter.

## In short

- `$T` parameters make generic functions; a type function returns a
  `type`.
- A constraint is a `requires` on `$` parameters, checked once per
  instantiation.
- Constants, `$` arguments and `#run` are evaluated while compiling,
  with every check of run time.
- `type_info` and `field_info` describe types; a function with a `type`
  parameter without `$` runs only at compile time.

## Exercises

1. Write a generic `sum(xs: []$T) -> T` that accepts only integer and
   float element types.
2. Write a compile-time function that counts the fields of type `int`
   of a struct, and print the count for a struct of your own.

Solutions: [chapter 12](solutions.md#chapter-12).

Next: [13. Macros: code as data](13-macros.md).
