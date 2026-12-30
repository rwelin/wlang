// rules: std.str.iter
// kind: run
// split, fields and lines: the pieces each yields, in brackets
fmt :: import "std/fmt"
str :: import "std/str"

pieces_split :: fn(sys: *System, s: string, sep: string) {
    it := str.split(s, sep)
    while p := str.split_next(&it) { _ = fmt.print(sys.stdout, "[%]", p) }
    _ = fmt.print(sys.stdout, "\n")
}

pieces_fields :: fn(sys: *System, s: string) {
    it := str.fields(s)
    while p := str.fields_next(&it) { _ = fmt.print(sys.stdout, "[%]", p) }
    _ = fmt.print(sys.stdout, "\n")
}

pieces_lines :: fn(sys: *System, s: string) {
    it := str.lines(s)
    while p := str.lines_next(&it) { _ = fmt.print(sys.stdout, "[%]", p) }
    _ = fmt.print(sys.stdout, "\n")
}

main :: fn(sys: *System) -> int {
    pieces_split(sys, "a,b,,c", ",")
    pieces_split(sys, "", ",")
    pieces_split(sys, ",", ",")
    pieces_split(sys, "aaa", "aa")
    pieces_split(sys, "x::y::", "::")
    pieces_fields(sys, " \tone two\r\nthree\x0b\x0c ")
    pieces_fields(sys, "   ")
    pieces_lines(sys, "a\r\nb\n\nc")
    pieces_lines(sys, "a\n")
    pieces_lines(sys, "\n")
    pieces_lines(sys, "")
    pieces_lines(sys, "x\r\r\n")
    return 0
}
