// rules: ct.known.fold
// kind: compile-error
// flags: --lib
A :: [3]int.{ 1, 2, 3 }
f :: fn(b: bool) {
    if b { x := A[3]; _ = x }
}
