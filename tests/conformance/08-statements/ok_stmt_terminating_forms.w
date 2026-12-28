// rules: stmt.term.def conf.impl.accept
// kind: check
// flags: --lib
E :: enum { a; b }
f :: fn(x: int, e: E) -> int {
    if x > 0 {
        return 1
    } else if x < 0 {
        return 2
    } else {
        switch e {
        case .a: return 3
        case .b: panic("no")
        }
    }
}
g :: fn() -> int {
    while true { }
}
h :: fn() -> int {
    { return 1 }
}
k :: fn() -> int {
    unsafe { return 1 }
}
