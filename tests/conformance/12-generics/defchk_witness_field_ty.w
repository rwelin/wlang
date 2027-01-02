// rules: generic.body.per_inst expr.select.kinds
// kind: compile-error
// A witness of the definition check of 13-comptime/dep_trap_if_binding.w before M2b (TD-C40).
f :: fn($T: type, deep: bool) -> int {
    if deep {
        if n := type_info(field_info(T, 0).ty).record { return n }
    }
    return 0
}
S :: struct { a: int }
main :: fn(sys: *System) -> int { return f(S, false) }
