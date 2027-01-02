// rules: ct.typeinfo.known ct.typeinfo.complete
// kind: compile-error
// A query of an incomplete type in a branch the evaluation does not take:
// E0907 at the query all the same (the instantiation's body is checked
// whole).
use :: fn($t: type, deep: bool) -> int {
    if deep { return unwrap(type_info(t).record) }
    return 0
}
T :: struct { p: [use(T, false) + 1]int }
main :: fn(sys: *System) -> int { t: T; return len(t.p) - 1 }
