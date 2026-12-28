// rules: generic.infer.twice generic.infer.order
// kind: compile-error
// flags: --lib
// within one parameter the pattern binds T twice: from Pair's first and
// second arguments
Pair :: fn($A: type, $B: type) -> type { return struct { a: A; b: B } }
first :: fn(p: Pair($T, $T)) -> T { return p.a }
f :: fn() -> int {
    p := Pair(int, u8).{ a = 1, b = 2 }
    return first(p)
}
