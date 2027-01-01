// rules: macro.splice.once
// kind: run
// an invocation is expanded as if once: the struct type its one expansion
// creates is the one type of R, used by a, b and take (a per-use
// expansion would make them different types); a second invocation creates
// another type
fmt :: import "std/fmt"
record :: fn() -> code { return #quote(struct { x: int }) }
R :: @record()
S :: @record()
take :: fn(r: R) -> int { return r.x }
main :: fn(sys: *System) -> int {
    a: R = .{ x = 5 }
    b: R = a
    _ = fmt.print(sys.stdout, "% %\n", take(b), R == S)
    return 0
}
