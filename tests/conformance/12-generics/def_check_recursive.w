// rules: generic.def.check generic.body.per_inst
// kind: compile-error
// A definition check that needs an instantiation of its own generic: the
// check is in progress, so the instantiation depth(0) proceeds, and its
// body reports the error at line 9 too. Both reports are at one place, so
// the error is shown once, the definition check's (reported first, with
// no instantiation chain). depth(3) is then not checked.
depth :: fn($N: int) -> int {
    b: bool = 1
    if N == 0 { return 0 }
    K :: depth(0)
    return K + N
}
main :: fn(sys: *System) -> int { return depth(3) - 3 }
