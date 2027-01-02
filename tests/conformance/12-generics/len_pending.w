// rules: generic.def.pending generic.def.rtdep
// kind: run
// len of a value of an inferred type is pending in the definition check
// (its comptime-knownness depends on the unknown type A), so K is a
// pending constant.
half :: fn(a: $A) -> int {
    K :: len(a)
    return K / 2
}
main :: fn(sys: *System) -> int { x: [4]int; return half(x) - 2 }
