// rules: ct.checked ct.trap.error trap.ct.error
// kind: compile-error
// flags: --lib --release
// audits are enabled at compile time even in release mode
check :: fn(x: int) -> int {
    audit(x > 0)
    return x
}
X :: check(0)
