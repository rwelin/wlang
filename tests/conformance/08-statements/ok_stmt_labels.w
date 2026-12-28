// rules: stmt.break.label conf.impl.accept
// kind: check
// flags: --lib
f :: fn() {
    outer: for i in 0..3 {
        inner: while true {
            if i == 1 { continue outer }
            break inner
        }
        for j in 0..3 {
            if j == 2 { break outer }
        }
    }
}
