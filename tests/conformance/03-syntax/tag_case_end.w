// rules: syn.tag.target
// kind: compile-error
// flags: --lib
// A #tag after the last case clause of a switch applies to nothing: E0224.
f :: fn(x: int) -> int {
    switch x {
    case 1: return 1
    else: return 0
    #tag 1
    }
}
