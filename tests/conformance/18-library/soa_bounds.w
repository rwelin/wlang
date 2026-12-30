// rules: std.macro.soa
// kind: trap
soa :: import "std/soa"
V :: struct { x: int }
@soa.derive(V, Vs, vs_make, vs_free, v_get, v_set)
main :: fn(sys: *System) -> int {
    vs, _ := vs_make(sys.alloc, 2)
    _ = v_get(&vs, 2)
    return 0
}
