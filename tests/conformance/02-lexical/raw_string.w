// rules: lex.raw.verbatim
// kind: run
io :: import "std/io"
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    s := `line one \n "no escapes"
line two`
    _ = io.write_str(sys.stdout, s)
    _ = fmt.print(sys.stdout, "|%\n", len(s))
    return 0
}
