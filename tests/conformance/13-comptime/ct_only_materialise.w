// rules: ct.only.runtime
// kind: compile-error
// A materialised value cannot contain a compile-time-only function.
fields :: fn(t: type) -> int { return 1 }
pick :: fn() -> fn(t: type) -> int { return fields }
main :: fn(sys: *System) -> int {
    f := #run pick()
    return 0
}
