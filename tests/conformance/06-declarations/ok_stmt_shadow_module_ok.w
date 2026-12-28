// rules: decl.shadow.local conf.impl.accept
// kind: check
// flags: --lib
x :: 3
int_like :: 4
f :: fn() -> int {
    x := 5
    len := 2
    return x + len
}
