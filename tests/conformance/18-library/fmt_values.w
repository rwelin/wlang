// rules: std.fmt.write_any trap.format.values trap.format.nested trap.format.depth
// kind: run
fmt :: import "std/fmt"
Suit :: enum { hearts; spades }
Bits :: enum u8 { a = 1; b = 200 }
Shape :: union { circle: f64; empty; named: string }
P :: struct { x: int; y: int }
Card :: struct { name: string; suit: Suit; c: rune; tag: ?string; size: f32 }
Meters :: distinct int
Handle :: distinct *P
Tree :: struct { kids: []Tree }
main :: fn(sys: *System) -> int {
    o := fmt.out(sys.stdout)
    p := P.{ x = 1, y = -2 }
    fmt.put(&o, "enum: % %\n", Suit.spades, Bits.b)
    none_int: ?int = none
    some_int: ?int = 5
    some_str: ?string = "verbatim"
    fmt.put(&o, "optional: % % %\n", none_int, some_int, some_str)
    xs := [3]int.{ 1, 2, 3 }
    empty: []int = xs[0..0]
    fmt.put(&o, "array: % slice: % empty: %\n", xs, xs[1..], empty)
    fmt.put(&o, "struct: % %\n", p, Tree.{})
    fmt.put(&o, "union: % % %\n", Shape.circle(2.5), Shape.empty, Shape.named("a b"))
    c := Card.{ name = "say \"hi\"\n", suit = .hearts, c = '\'', tag = none, size = 0.1 }
    fmt.put(&o, "nested: %\n", c)
    words := [2]string.{ "a, b", "" }
    fmt.put(&o, "strings: %\n", words)
    fmt.put(&o, "distinct: % %\n", cast(Meters, 7), cast(Handle, &p))
    f := main
    fmt.put(&o, "opaque: % % %\n", &p, f, NotFound)
    fmt.put(&o, "any: %\n", to_any(&p))
    // a slice that refers to the memory holding it
    loop: [1]Tree
    loop[0].kids = loop[..]
    fmt.put(&o, "deep: %\n", loop[0])
    return 0
}
NotFound :: error "not found"
