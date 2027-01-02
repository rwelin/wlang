// rules: code.ast.parse
// kind: run
// ast.show writes a SyntaxError's detail as "byte OFFSET: MESSAGE", and
// errors.show uses it.
ast :: import "std/ast"
errors :: import "std/errors"
fmt :: import "std/fmt"
str :: import "std/str"

Text :: struct { s: string }

text_write_str :: fn(data: any, s: string) -> Error {
    t := from_any(Text, data)
    t.s = ast.join(t.s, s)
    return ok
}

text_write :: fn(data: any, b: []u8) -> Error {
    s := ""
    unsafe { s = str.view_bytes(b) else return }
    return text_write_str(data, s)
}

// The text errors.show writes for the failure of parsing s.
shown :: fn(s: string) -> code {
    _, err, d := ast.parse_expr(s)
    t := Text.{}
    w := ast.Writer.{ data = to_any(&t), write = text_write, write_str = text_write_str }
    _ = errors.show(&w, err, d)
    return ast.value(t.s)
}

main :: fn(sys: *System) -> int {
    msg := @shown("a + ")
    _ = fmt.print(sys.stdout, "%\n", str.starts_with(msg, "byte 4: "))
    return 0
}
