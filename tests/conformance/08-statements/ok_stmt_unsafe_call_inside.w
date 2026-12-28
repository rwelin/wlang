// rules: stmt.unsafe.block conf.impl.accept
// kind: check
// flags: --lib
g :: unsafe fn() {}
f :: fn() {
    unsafe { g() }
}
h :: unsafe fn() { g() }
