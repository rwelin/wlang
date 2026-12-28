// rules: stmt.break.target
// kind: run
// a switch is not a break target: break leaves the enclosing loop
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    n := 0
    for i in 0..10 {
        switch i {
        case 3: break
        else: n += 1
        }
    }
    _ = fmt.print(sys.stdout, "%\n", n)
    return 0
}
