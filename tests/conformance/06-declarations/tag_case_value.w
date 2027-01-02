// rules: decl.tag.value
// kind: compile-error
// flags: --lib
// The tags of a case clause are evaluated in the scope of the switch, as
// part of the enclosing body's unit: compile-time-known (E0486) and
// materialisable (E0912) like every tag.
Refs :: struct { s: []int }
f :: fn(x: int) -> int {
    K :: 2
    switch x {
    #tag K
    case 1: return 1
    #tag x
    else: return 0
    }
}
g :: fn(x: int) -> int {
    switch x {
    #tag Refs.{}
    case 1: return 1
    else: return 0
    }
}
