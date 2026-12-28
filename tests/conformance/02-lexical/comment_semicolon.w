// rules: lex.comment.lf lex.semi.insert
// kind: run
io :: import "std/io"
main :: fn(sys: *System) -> int {
    x := 5 // the automatic semicolon is inserted at this line feed
    _ = io.write_str(sys.stdout, "ok\n") // also here
    return x - 5 // and here
}
