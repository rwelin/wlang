// rules: instr.zone.name conf.impl.accept
// kind: check
// flags: --lib
N :: "n"
M :: N
T :: fn($X: type) {
    #zone type_name(X) { #count N, 2 }
}
f :: fn(n: int) -> int {
    T(int)
    #zone M {
        if n > 0 { return n }
    }
    #zone "x" { return 0 }
}
