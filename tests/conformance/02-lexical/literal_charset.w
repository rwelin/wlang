// rules: lex.literal.charset lex.src.charset
// kind: run
// non-ASCII text and tabs are allowed in comments and literals: ünïcödé
io :: import "std/io"
main :: fn(sys: *System) -> int {
    _ = io.write_str(sys.stdout, "ünï	cödé ✓\n")
    _ = io.write_str(sys.stdout, `raw ✓	tab
`)
    return 0
}
