// rules: ct.known.fold
// kind: compile-error
// flags: --lib
K :: 0
f :: fn(b: bool) {
    if b { x := [1]int.{ 3 / K }; _ = x }
}
