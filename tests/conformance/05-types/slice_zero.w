// rules: type.slice.zero type.slice.view mem.ref.empty
// kind: trap
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    s : []int
    t := s[..]
    _ = fmt.print(sys.stdout, "% %\n", len(s), len(t))
    for x in s { _ = fmt.print(sys.stdout, "never %\n", x) }
    return s[0]
}
