// rules: mem.unsafe.context conf.impl.accept
// kind: check
// flags: --lib
f :: fn(p: rawptr) -> uint {
    unsafe {
        return cast(uint, p)
    }
}
