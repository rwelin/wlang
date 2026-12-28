// rules: stmt.for.bindings stmt.for.forms stmt.for.once
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a := [3]int.{ 1, 2, 3 }
    ps : [3]*int = .{ &a[0], &a[0], &a[0] }
    for &x, i in a {
        ps[i] = x
    }
    ps[2].* = 30
    for x in a {
        a[2] = 99                 // the array place's address was taken once; x reads the current element
        _ = fmt.print(sys.stdout, "% ", x)
    }
    _ = fmt.print(sys.stdout, "\n")
    for _, i in "héllo" { _ = fmt.print(sys.stdout, "%", i) }
    _ = fmt.print(sys.stdout, "\n")
    return 0
}
