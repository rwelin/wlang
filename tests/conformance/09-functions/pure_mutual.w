// rules: fn.pure.transitive fn.pure.inferred fn.pure.meaning
// kind: run
// mutually recursive functions are pure unless one is locally impure;
// writing own locals and reading through references is pure
fmt :: import "std/fmt"
even :: fn(n: int) -> bool {
    if n == 0 { return true }
    return odd(n - 1)
}
odd :: fn(n: int) -> bool {
    if n == 0 { return false }
    return even(n - 1)
}
sum :: fn(xs: []int) -> int {
    t := 0
    for x in xs { t += x }
    return t
}
f :: fn(xs: []int) -> int
    requires even(len(xs))
    ensures sum(xs) >= 0
{
    assert(odd(3) && sum(xs) == 6)
    return 0
}
main :: fn(sys: *System) -> int {
    xs := [2]int.{ 2, 4 }
    _ = fmt.print(sys.stdout, "%\n", f(xs[..]))
    return 0
}
