// rules: code.type.ct_only
// kind: compile-error
// A code value cannot exist at run time.
main :: fn(sys: *System) -> int {
    q := #quote(1 + 1)
    return 0
}
