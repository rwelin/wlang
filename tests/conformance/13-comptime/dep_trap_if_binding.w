// rules: ct.trap.dep ct.trap.stmt stmt.if.unwrap
// kind: run
// The same for an if statement's binding.
f :: fn($T: type, deep: bool) -> int {
    if deep {
        if n := type_info(field_info(T, 0).type).record { return n }
    }
    return 0
}
main :: fn(sys: *System) -> int { return f(int, false) }
