// rules: std.macro.soa
// kind: run
fmt :: import "std/fmt"
soa :: import "std/soa"
Body :: struct { mass: f64; pos: [2]f64; id: int }
@soa.derive(Body, Bodies, bodies_make, bodies_free, body_get, body_set)
main :: fn(sys: *System) -> int {
    bs, err := bodies_make(sys.alloc, 4)
    if err != ok { return 1 }
    defer bodies_free(sys.alloc, bs)
    for i in 0..bs.len { body_set(&bs, i, Body.{ mass = cast(f64, i), pos = [2]f64.{ 1.0, cast(f64, -i) }, id = 10 + i }) }
    b := body_get(&bs, 3)
    _ = fmt.print(sys.stdout, "% % % % %\n", bs.len, len(bs.mass), b.mass, b.pos[1], bs.id[2])
    return 0
}
