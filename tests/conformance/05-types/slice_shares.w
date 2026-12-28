// rules: type.slice.view expr.slice.result
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a := [5]int.{ 1, 2, 3, 4, 5 }
    s := a[1..4]
    t := s[1..]
    t[0] = 30
    s[2] = 40
    _ = fmt.print(sys.stdout, "% % % % % | % %\n", a[0], a[1], a[2], a[3], a[4], len(s), len(t))
    return 0
}
