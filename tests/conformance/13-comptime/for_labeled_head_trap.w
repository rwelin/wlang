// rules: ct.trap.stmt stmt.eval.own
// kind: trap
// A labelled for whose header traps after a side-effecting range start:
// the start is evaluated, then the trap.
fmt :: import "std/fmt"
say :: fn(sys: *System, s: string) -> int { _ = fmt.print(sys.stdout, "%\n", s); return 0 }
f :: fn($T: type, sys: *System, d: bool) -> int {
    if d {
        outer: for i in say(sys, "head")..field_info(T, 0).offset {
            break outer
        }
    }
    return 1
}
main :: fn(sys: *System) -> int { k := 1; return f(int, sys, k > 0) }
