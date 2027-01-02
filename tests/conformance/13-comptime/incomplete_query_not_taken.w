// rules: ct.typeinfo.known ct.typeinfo.complete
// kind: run
// An evaluation that does not call the instantiation with the query.
count :: fn($t: type) -> int { return unwrap(type_info(t).record) }
S :: struct { a: int; b: int }
use :: fn($t: type, deep: bool) -> int {
    if deep { return count(t) }
    return 0
}
T :: struct { p: [use(T, false) + 1]int }
main :: fn(sys: *System) -> int { t: T; return len(t.p) - 1 }
