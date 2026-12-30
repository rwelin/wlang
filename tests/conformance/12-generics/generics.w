// rules: generic.param.explicit generic.param.inferred generic.infer.order generic.typefn.memo type.identity.memo generic.inst.cache generic.req.inst
// kind: run
// Generics (spec 12): inference, explicit and value parameters, type
// functions, recursion through generics, instantiation identity.
fmt :: import "std/fmt"
mem :: import "std/mem"

larger :: fn(a: $T, b: T) -> T {
    if a > b { return a }
    return b
}

sum :: fn(xs: []$T) -> T
    requires type_info(T).integer != none || type_info(T).float != none
{
    total: T = 0
    for x in xs { total += x }
    return total
}

first_or :: fn(xs: []$T, d: T) -> T {
    if len(xs) == 0 { return d }
    return xs[0]
}

deref :: fn(p: *$T) -> T { return p.* }
unwrap_or :: fn(x: ?$T, d: T) -> T {
    if v := x { return v }
    return d
}
count :: fn(a: [$N]$T) -> int { return N }

repeat :: fn($N: int, x: $T) -> [N]T {
    r: [N]T
    for i in 0..N { r[i] = x }
    return r
}

zero :: fn($T: type) -> T { return T.{} }

Pair :: fn($A: type, $B: type) -> type {
    return struct { pub first: A; pub second: B }
}
pair :: fn(a: $A, b: $B) -> Pair(A, B) {
    return Pair(A, B).{ first = a, second = b }
}
swap :: fn(p: Pair($A, $B)) -> Pair(B, A) {
    return pair(p.second, p.first)
}

Vec :: fn($N: int) -> type
    requires N > 0
{
    return struct { pub v: [N]f64 }
}
dot :: fn(a: Vec($N), b: Vec(N)) -> f64 {
    s := 0.0
    for i in 0..N { s += a.v[i] * b.v[i] }
    return s
}

// recursion through generics: a different instantiation at every level
depth :: fn(x: $T, n: int) -> int {
    if n == 0 { return 0 }
    return 1 + depth(x, n - 1)
}
power :: fn(x: $T, n: int) -> T {
    if n == 0 { return 1 }
    return x * power(x, n - 1)
}

Wrapper :: fn($T: type) -> type {
    Inner :: struct { pub item: T }
    return Inner
}

printer :: fn(sys: *System, x: $T) {
    _ = fmt.print(sys.stdout, "<%: %> ", type_name(T), x)
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % %\n", larger(3, 9), larger(2.5, -1.0), larger(cast(u8, 7), 3))
    ints := [_]int.{ 1, 2, 3, 4 }
    fl := [_]f64.{ 0.5, 0.25 }
    bytes := [_]u8.{ 200, 50 }
    _ = fmt.print(sys.stdout, "% % %\n", sum(ints[..]), sum(fl[..]), sum(bytes[..1]))
    _ = fmt.print(sys.stdout, "% %\n", first_or(ints[..0], 7), first_or(ints[1..], 7))
    k := 5
    o: ?string = none
    _ = fmt.print(sys.stdout, "% % % %\n", deref(&k), unwrap_or(o, "dflt"), unwrap_or(maybe_int(), 0), count(ints))
    r := repeat(3, "ab")
    _ = fmt.print(sys.stdout, "% % %\n", len(r), r[2], zero(int))
    p := pair(1, "one")
    q := swap(p)
    _ = fmt.print(sys.stdout, "% % % %\n", p.first, p.second, q.first, q.second)
    _ = fmt.print(sys.stdout, "%\n%\n", type_name(Pair(int, string)), type_name(Pair(string, int)))
    a := Vec(3).{ v = .{ 1.0, 2.0, 3.0 } }
    _ = fmt.print(sys.stdout, "% % %\n", dot(a, a), depth("s", 10), power(3, 4))
    // identity: the same arguments give the same type, different ones a new one
    x: Pair(int, string) = p
    w1 := Wrapper(int).{ item = 1 }
    w2 := Wrapper(int).{ item = 2 }
    w2 = w1
    _ = fmt.print(sys.stdout, "% % %\n", x.first, w2.item, type_name(Wrapper(bool)))
    printer(sys, 42)
    printer(sys, true)
    printer(sys, 'w')
    _ = fmt.print(sys.stdout, "\n")
    return 0
}

maybe_int :: fn() -> ?int { return 12 }
