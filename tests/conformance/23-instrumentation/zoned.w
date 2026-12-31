// rules: instr.prof.zoned
// kind: instr
// @prof.zoned encloses the body of a function literal in a zone; its
// contracts stay outside: the second call's requires trap is not in a zone.
fmt :: import "std/fmt"
prof :: import "std/prof"
half :: @prof.zoned("half", fn(x: int) -> int requires x > 0 {
    @prof.count("half.calls")
    return x / 2
})
main :: fn(sys: *System) -> int {
    n := 8
    _ = fmt.print(sys.stdout, "%\n", half(n))
    n = 0
    _ = fmt.print(sys.stdout, "%\n", half(n))
    return 0
}
