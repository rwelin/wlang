io :: import "std/io"
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    s := `a
b`
    _ = fmt.print(sys.stdout, "% %|%\n", len(s), s[0..1], s[2..])
    return 0
}
