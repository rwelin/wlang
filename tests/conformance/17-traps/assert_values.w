// rules: trap.format.values trap.format.nested assert.format.types
// kind: trap
Suit :: enum { hearts; spades }
Shape :: union { circle: f64; empty }
Card :: struct { name: string; suit: Suit; shape: Shape; seen: ?[]int }
main :: fn(sys: *System) -> int {
    xs := [2]int.{ 4, 5 }
    c := Card.{ name = "ace", suit = .spades, shape = .circle(1.5), seen = xs[..] }
    p := &c
    assert(c.name == "king", "card % at %, % %", c, p, xs, Shape.empty)
    return 0
}
