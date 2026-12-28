// rules: lex.string.value lex.escape.x lex.escape.u
// kind: run
io :: import "std/io"
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    s := "tab\there\\back \"q\" \'s\' \x41 \u{e9}\u{20AC}\u{1F600}\n"
    _ = io.write_str(sys.stdout, s)
    t := "\x7F\0\r"
    _ = fmt.print(sys.stdout, "% % % % %\n", len(s), len(t), t[0], t[1], t[2])
    return 0
}
