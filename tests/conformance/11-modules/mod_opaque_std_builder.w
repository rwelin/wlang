// rules: mod.vis.field_access
// kind: compile-error
// flags: --lib
str :: import "std/str"
f :: fn(sys: *System) -> int {
    b := str.builder(sys.alloc)
    return b.n
}
