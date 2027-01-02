// rules: fn.requires.ct_params generic.req.inst ct.trap.fail
// kind: compile-error
// cmd: run
// A clause that holds for the first instantiation and fails for the
// second: E0607 for the second only.
one :: fn($T: type) -> int requires type_info(T).record == none { return 1 }
P :: struct { a: int }
f :: fn($T: type) -> int { return one(T) }
main :: fn(sys: *System) -> int { return f(int) + f(P) }
