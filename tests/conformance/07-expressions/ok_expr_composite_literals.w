// rules: expr.lit.struct expr.lit.array expr.lit.empty expr.lit.optional conf.impl.accept
// kind: check
// flags: --lib
P :: struct { x: int; y: int; name: string }
f :: fn() -> int {
    a := P.{ x = 1, y = 2 }
    b : P = .{ name = "b" }
    c := [3]int.{1, 2, 3}
    d := [_]u8.{1, 2}
    e : [4]int = .{}
    g := []int.{}
    h : ?P = .{ x = 3 }
    return a.x + b.y + c[0] + cast(int, d[1]) + e[0] + len(g)
}
