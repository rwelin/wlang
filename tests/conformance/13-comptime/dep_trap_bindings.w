// rules: ct.trap.dep ct.trap.stmt stmt.if.unwrap
// kind: run
// Dependent traps in if bindings and local variables under a run-time
// condition.
f :: fn($T: type, deep: bool) -> int {
    if deep {
        if n := type_info(T).record {
            return n + field_info(T, 0).offset
        }
    }
    return 0
}
E :: enum { a; b }
g :: fn($T: type, deep: bool) -> int {
    if deep {
        if v := member_info(T, 0).value > 0 {
            return 1
        }
    }
    return 0
}
h :: fn($T: type, deep: bool) -> int {
    if deep {
        x := field_info(T, 0).offset
        return x
    }
    return 0
}
main :: fn(sys: *System) -> int { return f(int, false) + h(int, false) }
