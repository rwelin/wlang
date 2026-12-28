// rules: generic.any.from generic.any.to conf.impl.accept
// kind: check
// flags: --lib
f :: fn(x: *int) -> int {
    a := to_any(x)
    if any_is(a, int) {
        p := from_any(int, a)
        return p.* + cast(int, any_id(a)) + len(any_type_name(a))
    }
    return cast(int, type_id(int))
}
