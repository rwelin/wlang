// rules: ct.trap.dep ct.trap.fail ct.must.exec
// kind: compile-error
// cmd: run
// Mutually recursive instantiations whose failure must execute: an error.
a :: fn($T: type, n: int) -> int {
    if n > 0 { return b(T, n - 1) }
    return field_info(T, 0).offset
}
b :: fn($T: type, n: int) -> int {
    x := a(T, n)
    return x + field_info(T, 3).offset
}
main :: fn(sys: *System) -> int { return b(int, 3) + b(bool, 2) }
