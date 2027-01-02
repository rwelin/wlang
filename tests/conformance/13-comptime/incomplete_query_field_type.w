// rules: ct.typeinfo.known
// kind: compile-error
// An evaluation as a field type: not a type (E0401).
use :: fn($t: type, deep: bool) -> int {
    if deep { return unwrap(type_info(t).record) }
    return 0
}
T :: struct { p: [1]int; q: use(T, false) == 0 }
main :: fn(sys: *System) -> int { return 0 }
