// rules: syn.fn.skip_semi
// kind: run
// one automatic ";" before "requires", "ensures" or "{" after a signature
// is skipped
fmt :: import "std/fmt"
half :: fn(x: int) -> (r: int)
    requires x % 2 == 0
    ensures r * 2 == x
{
    return x / 2
}
id :: fn(x: int) -> int
{
    return x
}
main :: fn(sys: *System) -> int
{
    _ = fmt.print(sys.stdout, "% %\n", half(8), id(5))
    return 0
}
