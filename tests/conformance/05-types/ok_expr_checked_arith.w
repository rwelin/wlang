// rules: type.int.checked conf.impl.accept
// kind: check
// flags: --lib
f :: fn(a: int, b: int) -> int {
    s, o := add_checked(a, b)
    if o { return 0 }
    return s
}
