// w1 expand lists the program's expansions, not a definition check's:
// h's @m(5) and g's pending @m(size_of(T)) are the checks' only.
ast :: import "std/ast"
m :: fn(n: int) -> code { return ast.int_lit(cast(u64, n)) }
g :: fn($T: type) -> int { return @m(2) + @m(size_of(T)) }
h :: fn($T: type) -> int { return @m(5) }
main :: fn(sys: *System) -> int { return g(int) - 10 }
