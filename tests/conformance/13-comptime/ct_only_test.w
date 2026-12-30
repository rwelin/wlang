// rules: ct.only.runtime
// kind: compile-error
// flags: --lib
fields :: fn(t: type) -> int { return unwrap(type_info(t).record) }
S :: struct { a: int; b: int }
test "at compile time" { assert(#run fields(S) == 2) }
test "at run time" { assert(fields(S) == 2) }
