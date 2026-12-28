// rules: fn.variadic.any conf.impl.accept
// kind: check
// flags: --lib
count :: fn(args: ..any) -> int { return len(args) }
S :: struct { a: int }
f :: fn(a: any, s: S) -> int {
    return count() + count(1, 2.5, 'c', "s", true, s, a, ok)
}
