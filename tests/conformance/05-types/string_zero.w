// rules: type.string.zero type.string.len type.string.eq
// kind: run
fmt :: import "std/fmt"
S :: struct { name: string }
main :: fn(sys: *System) -> int {
    s : string
    t := S.{}
    _ = fmt.print(sys.stdout, "% % % [%]\n", len(s), s == "", t.name == s, s)
    _ = fmt.print(sys.stdout, "% %\n", "ab" == "ab", "ab" != "abc")
    return 0
}
