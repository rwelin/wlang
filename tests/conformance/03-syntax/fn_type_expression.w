// rules: syn.fn.literal_or_type type.expr.position
// kind: run
// a signature followed by neither contracts nor a body is a function type
fmt :: import "std/fmt"
Unary :: fn(x: int) -> int
Pair :: fn(a: int, b: string) -> (bool, Error)
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n%\n", type_name(Unary), type_name(Pair))
    return 0
}
