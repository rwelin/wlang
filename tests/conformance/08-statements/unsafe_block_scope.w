// rules: stmt.unsafe.block mem.unsafe.context
// kind: run
fmt :: import "std/fmt"
raw :: import "std/raw"
main :: fn(sys: *System) -> int {
    x := 0
    unsafe {
        y := 41              // an ordinary block for scoping and defer
        defer x += 1
        x = y
    }
    _ = fmt.print(sys.stdout, "%\n", x)
    return 0
}
