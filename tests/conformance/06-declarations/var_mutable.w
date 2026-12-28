// rules: decl.var.mutable decl.binding.immutable
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    x := 1
    x = 2
    y : int = 3
    y += x
    z : [2]int
    z[1] = y
    _ = fmt.print(sys.stdout, "% % %\n", x, y, z[1])
    return 0
}
