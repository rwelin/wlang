// rules: generic.body.per_inst expr.select.kinds
// kind: compile-error
// A witness of the M2a definition check (docs/tech-debt.md): g(E, false) reports E0453
// at the place the definition check of 13-comptime/dep_trap_bindings.w reports it.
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
main :: fn(sys: *System) -> int { return f(int, false) + g(E, false) + h(int, false) }
