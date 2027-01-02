// rules: ct.trap.fail ct.trap.dep generic.req.inst
// kind: run
// The same through a compile-time requires clause (exit 1).
cnt :: fn($T: type) -> int requires type_info(T).record != none { return 2 }
arr :: fn($T: type) -> int requires cnt(T) > 0 { return 1 }
use :: fn($T: type, deep: bool) -> int {
    if deep { return arr(T) }
    return 0
}
P :: struct { a: int }
main :: fn(sys: *System) -> int { return use(int, false) + use(P, true) }
