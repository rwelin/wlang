// rules: lex.ident.case
// kind: run
fmt :: import "std/fmt"
value :: 1
Value :: 2
VALUE :: 3
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % %\n", value, Value, VALUE)
    return 0
}
