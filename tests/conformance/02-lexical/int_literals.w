// rules: lex.int.underscore lex.int.digits expr.untyped.int
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % %\n", 1_000_000, 0xFF_ff, 0o7_7, 0b1010_0101)
    _ = fmt.print(sys.stdout, "% %\n", 0, 0x0)
    big : u64 = 18446744073709551615
    _ = fmt.print(sys.stdout, "%\n", big)
    return 0
}
