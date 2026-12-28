// rules: syn.case.end stmt.switch.no_fallthrough
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    for x in 0..4 {
        switch x {
        case 0:
            _ = fmt.print(sys.stdout, "zero ")
            _ = fmt.print(sys.stdout, "still zero ")
        case 1:
        case 2: _ = fmt.print(sys.stdout, "two "); _ = fmt.print(sys.stdout, "again ")
        else:
            _ = fmt.print(sys.stdout, "other ")
        }
    }
    _ = fmt.print(sys.stdout, "\n")
    return 0
}
