// rules: ct.trap.fail ct.trap.dep generic.req.inst
// kind: run
// An invalid instantiation called in another generic's signature makes
// that instantiation invalid, and a call of it under a run-time condition
// is a dependent trap (exit 2).
cnt :: fn($T: type) -> int requires type_info(T).record != none { return 2 }
arr :: fn($T: type) -> [cnt(T)]int {
    r: [cnt(T)]int
    return r
}
use :: fn($T: type, deep: bool) -> int {
    if deep { return len(arr(T)) }
    return 0
}
P :: struct { a: int }
main :: fn(sys: *System) -> int { return use(int, false) + use(P, true) }
