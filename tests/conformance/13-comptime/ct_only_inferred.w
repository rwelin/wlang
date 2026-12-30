// rules: ct.only.fn ct.only.runtime
// kind: compile-error
// Compile-time-onlyness is inferred through calls: helper is
// compile-time-only, so main cannot call it; other is not.
fields :: fn(t: type) -> int { return unwrap(type_info(t).record) }
S :: struct { a: int; b: int }
helper :: fn() -> int { return fields(S) }
indirect :: fn() -> int { return helper() + 1 }
other :: fn() -> int { return #run fields(S) }
main :: fn(sys: *System) -> int {
    a := other()
    return indirect() - a
}
