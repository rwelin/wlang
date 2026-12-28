// rules: syn.fn.literal_or_type syn.fn.skip_semi
// kind: run
// a function type in expression context followed by "{" on the next line is
// a literal; parenthesised, it is a type
fmt :: import "std/fmt"
F :: (fn(x: int) -> int)
G :: fn(x: int) -> int
{
    return x + 100
}
main :: fn(sys: *System) -> int {
    f : F = G
    _ = fmt.print(sys.stdout, "% %\n", f(1), type_name(F))
    return 0
}
