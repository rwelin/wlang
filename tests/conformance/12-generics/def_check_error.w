// rules: generic.def.check generic.def.pending
// kind: compile-error
// The definition check reports an error that no binding avoids, in a
// generic that nothing instantiates (never) and in one that main does
// (first). An erroneous generic's instantiations are not checked: the
// error of first(i64) at line 16 is not reported. Its calls checked after
// the definition check make no instantiation: K needs the body of
// size_at(2), so its definition check runs first, and the call
// size_at(1) after it does not report its violated clause (E0607).
never :: fn($T: type) -> T {
    n: int = "one"
    x: T
    return x
}
first :: fn(xs: []$T) -> T {
    y := xs[0] + 1.5        // pending on T: an error for i64 only
    n: bool = 2
    return xs[0]
}
size_at :: fn($N: int) -> int requires N > 1 {
    s: string = N
    return N
}
main :: fn(sys: *System) -> int {
    a := [2]int.{ 1, 2 }
    K :: size_at(2)
    x := size_at(1)
    return first(a[..]) + x
}
