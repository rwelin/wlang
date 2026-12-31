// rules: std.macro.derive
// kind: run
fmt :: import "std/fmt"
derive :: import "std/derive"
Kind :: enum { a; b }
Key :: struct {
    name: string
    n: i8
    big: u64
    k: Kind
    flags: [2]bool
    inner: ?Kind
    r: rune
}
@derive.eq(Key, key_eq)
@derive.hash(Key, key_hash)
main :: fn(sys: *System) -> int {
    p := Key.{ name = "k", n = -3, big = 0xFFFF_FFFF_FFFF_FFFF, k = .b, inner = Kind.a, r = 'x' }
    q := p
    _ = fmt.print(sys.stdout, "% %", key_eq(p, q), key_hash(0, p) == key_hash(0, q))
    q.flags[1] = true
    _ = fmt.print(sys.stdout, " % %", key_eq(p, q), key_hash(0, p) == key_hash(0, q))
    q = p
    q.inner = none
    _ = fmt.print(sys.stdout, " % %", key_eq(p, q), key_hash(0, p) == key_hash(0, q))
    q = p
    q.name = "j"
    _ = fmt.print(sys.stdout, " %\n", key_eq(p, q))
    return 0
}
