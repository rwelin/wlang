fmt :: import "std/fmt"

// Inferred $T: bound by matching the argument type against []$T.
sum :: fn(xs: []$T) -> T
    requires type_info(T).integer != none || type_info(T).float != none
{
    total : T = 0
    for x in xs { total += x }
    return total
}

// Explicit $T, and a type function: a function that returns a type.
Pair :: fn($A: type, $B: type) -> type {
    return struct { pub first: A; pub second: B }
}

swap :: fn(p: Pair($A, $B)) -> Pair(B, A) {
    return Pair(B, A).{ first = p.second, second = p.first }
}

main :: fn(sys: *System) -> int {
    ints := [_]int.{ 1, 2, 3 }
    floats := [_]f64.{ 0.5, 0.25 }
    _ = fmt.print(sys.stdout, "% %\n", sum(ints[..]), sum(floats[..]))
    p := Pair(int, string).{ first = 1, second = "one" }
    q := swap(p)
    _ = fmt.print(sys.stdout, "% % : %\n", q.first, q.second, type_name(type_of(q)))
    return 0
}
