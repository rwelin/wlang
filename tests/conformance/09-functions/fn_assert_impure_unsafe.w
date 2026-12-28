// rules: fn.contract.pure
// kind: compile-error
// flags: --lib
raw :: unsafe fn() -> bool { return true }
wrap :: fn() -> bool {
    unsafe { return raw() }
}
f :: fn() { assert(wrap()) }
