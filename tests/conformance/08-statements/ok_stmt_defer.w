// rules: stmt.defer.scope conf.impl.accept
// kind: check
// flags: --lib
f :: fn() -> int {
    x := 1
    defer x = 2
    defer {
        for i in 0..3 {
            if i == 1 { break }
        }
    }
    return x
}
