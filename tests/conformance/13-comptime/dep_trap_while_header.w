// rules: ct.trap.dep ct.trap.stmt ct.trap.fail
// kind: trap
// args: x
// The same for a while condition.
fmt :: import "std/fmt"
say :: fn(sys: *System, s: string) -> int { _ = fmt.print(sys.stdout, "%\n", s); return 1 }
f :: fn($T: type, sys: *System, deep: bool) -> int {
    s := 0
    if deep {
        for i in say(sys, "hdr")..field_info(T, 0).offset {
            s += i
        }
    }
    return s
}
g :: fn($T: type, sys: *System, deep: bool) -> int {
    s := 0
    if deep {
        while say(sys, "w") > 0 && field_info(T, 0).offset > 0 {
            s += 1
        }
    }
    return s
}
main :: fn(sys: *System) -> int {
    _ = f(int, sys, false)
    _ = g(int, sys, false)
    if len(sys.args) > 1 { return g(int, sys, true) }
    return f(int, sys, true)
}
