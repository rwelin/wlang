// rules: ct.registry.ct ct.materialise.refs
// kind: compile-error
// A StaticId obtained at compile time cannot be materialised (E0906).
R :: struct {}
X :: static_id(R, "x")
main :: fn(sys: *System) -> int {
    y := #run static_id(R, "y")
    return 0
}
