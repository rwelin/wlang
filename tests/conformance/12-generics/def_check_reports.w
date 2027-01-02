// rules: generic.def.check generic.def.pending generic.def.select stmt.term.missing
// kind: compile-error
// flags: --lib
// The definition check reports, without instantiations: an error that no
// binding of T removes; an error in an expression pending on T whose
// operands' types are known; ends that every binding reaches (also when
// the pending selection is the else-if of a run-time one, or in a loop).
latent :: fn(x: $T) -> int {
    y: int = "one"
    return y
}
pending :: fn($T: type) -> int {
    K :: size_of(T)
    return K + "one"
}
b_stale :: fn($K: bool, rt: bool) -> int {
    if rt { x := 1 } else if K { return 2 }
}
ends_always :: fn($K: bool) -> int {
    for i in 0..3 {
        if K { return i }
    }
}
