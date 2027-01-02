// rules: ct.trap.dep ct.trap.stmt
// kind: run
// A dependent trap in a for range whose body does not use the binding.
f :: fn($T: type, deep: bool) -> int {
    s := 0
    if deep {
        for i in 0..field_info(T, 0).offset { s += 1 }
    }
    return s
}
main :: fn(sys: *System) -> int { return f(int, false) }
