// rules: ct.registry.order
// kind: trap
// static_at with an index outside 0..static_count(R) traps (bounds).
R :: struct {}
main :: fn(sys: *System) -> int {
    _ = static_id(R, "only")
    i := static_count(R)
    _ = static_at(R, i)
    return 0
}
