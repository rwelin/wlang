// rules: ct.known.fold
// kind: compile-error
// flags: --lib
P :: struct { a: [2]int }
f :: fn(b: bool) {
    if b { x := P.{ a = .{ 1, 2 } }.a[2]; _ = x }
}
