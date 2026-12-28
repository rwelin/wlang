// rules: fn.contract.audit build.mode.audit
// kind: run
// flags: --release
// a disabled audit clause is not evaluated
fmt :: import "std/fmt"
pos :: fn(x: int) -> int
    requires audit x > 0
    ensures audit x > 100
{
    return x
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", pos(-1))
    return 0
}
