// rules: decl.scope.labels stmt.break.label
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    l := 7                      // labels are in a separate namespace
    l: for i in 0..3 {
        if i == 1 { break l }
        _ = fmt.print(sys.stdout, "a%", i)
    }
    l: while true { break l }
    _ = fmt.print(sys.stdout, " %\n", l)
    return 0
}
