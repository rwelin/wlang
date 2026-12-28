// rules: ct.materialise.refs
// kind: compile-error
// flags: --lib
mem :: import "std/mem"
xs :: fn() -> []int { return .{} }
f :: fn() -> int {
    s := #run xs()
    return len(s)
}
