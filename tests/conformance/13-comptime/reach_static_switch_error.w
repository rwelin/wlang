// rules: stmt.switch.static stmt.reach.static
// kind: run
// Static switches on errors and runes in instantiations.
fmt :: import "std/fmt"
Bad :: error "bad"
Worse :: error "worse"
g :: fn($e: Error) -> int {
    switch e {
    case Bad: return 1
    case Worse: return 2
    else: return 3
    }
}
r :: fn($c: rune) -> int {
    switch c {
    case 'a': return 1
    case 'b', 'c': return 2
    else: return 3
    }
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", r('c'), r('z'))
    _ = fmt.print(sys.stdout, "% %\n", g(Bad), g(Worse))
    return 0
}
