// rules: ct.where.positions ct.where.any_fn ct.materialise.ok decl.const.comptime stmt.switch.values
// kind: run
// Compile-time execution (spec 13): constants, #run, tables, positions.
fmt :: import "std/fmt"

fib :: fn(n: int) -> int
    requires n >= 0
{
    if n < 2 { return n }
    return fib(n - 1) + fib(n - 2)
}

Entry :: struct { name: string; square: int; odd: bool }

// a table computed by a loop at compile time
squares :: fn() -> [8]Entry {
    t: [8]Entry
    names := [_]string.{ "zero", "one", "two", "three", "four", "five", "six", "seven" }
    for i in 0..8 {
        t[i] = Entry.{ name = names[i], square = i * i, odd = i % 2 == 1 }
    }
    return t
}
TABLE :: squares()

Shape :: union { circle: f64; rect: struct { w: f64; h: f64 }; empty }
pick :: fn(k: int) -> Shape {
    if k == 0 { return .circle(1.5) }
    if k == 1 { return .empty }
    return .rect(.{ w = 2.0, h = 3.0 })
}
SHAPES :: [_]Shape.{ pick(0), pick(1), pick(2) }

maybe :: fn(x: int) -> ?int {
    if x > 0 { return x * 10 }
    return none
}
SOME :: maybe(4)
NONE :: maybe(-1)

join :: fn(a: string, b: string) -> string {
    if a == "" { return b }
    return a
}
GREETING :: join("", "compile time")

double :: fn(x: int) -> int { return 2 * x }
twice_fn :: fn(k: int) -> fn(x: int) -> int {
    return double
}
F :: twice_fn(0)

N :: fib(6)
Small :: enum { a = cast(u32, fib(4)); b = cast(u32, fib(5)); c }

classify :: fn(x: int) -> string {
    switch x {
    case fib(5): return "fib5"
    case #run fib(7): return "fib7"
    else: return "other"
    }
}

local :: fn() -> int {
    K :: fib(12) + 1          // block-scope constant
    arr: [fib(5)]int          // array length at compile time
    return K + len(arr)
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "fib(20) = %, #run = %\n", fib(20), #run fib(21))
    for e in TABLE {
        if e.odd { _ = fmt.print(sys.stdout, "% % ", e.name, e.square) }
    }
    _ = fmt.print(sys.stdout, "\n")
    for s in SHAPES {
        switch s {
        case .circle(r): _ = fmt.print(sys.stdout, "circle % ", r)
        case .rect(q): _ = fmt.print(sys.stdout, "rect %x% ", q.w, q.h)
        case .empty: _ = fmt.print(sys.stdout, "empty ")
        }
    }
    _ = fmt.print(sys.stdout, "\n")
    if v := SOME { _ = fmt.print(sys.stdout, "some % ", v) }
    if NONE == none { _ = fmt.print(sys.stdout, "none\n") }
    _ = fmt.print(sys.stdout, "% % %\n", GREETING, F(21), N)
    _ = fmt.print(sys.stdout, "% % %\n", cast(int, Small.a), cast(int, Small.b), cast(int, Small.c))
    _ = fmt.print(sys.stdout, "% % %\n", classify(5), classify(13), classify(4))
    _ = fmt.print(sys.stdout, "%\n", local())
    return 0
}
