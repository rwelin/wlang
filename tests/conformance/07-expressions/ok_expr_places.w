// rules: expr.place.def conf.impl.accept
// kind: check
// flags: --lib
S :: struct { a: [3]int; p: *int }
f :: fn(s: *S, xs: []int) {
    s.a[0] = 1
    s.p.* = 2
    xs[1] = 3
    local := [2]int.{0, 0}
    local[1] = 4
    q := &local[0]
    q.* = 5
}
