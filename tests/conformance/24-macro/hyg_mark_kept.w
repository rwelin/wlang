// rules: macro.hyg.mark macro.hyg.resolve macro.hyg.unique
// kind: run
// outer's quote passes its own `y` to inner, whose quote binds another `y`.
// When inner's result is spliced, the argument's `y` already has outer's
// mark and keeps it: it resolves to outer's y (41), inner's own `y` to
// inner's (1), and the two bindings do not conflict.
fmt :: import "std/fmt"
inner :: fn(dst: code, e: code) -> code { return #quote { y := 1; $(dst) = $(e) + y } }
outer :: fn(dst: code) -> code { return #quote { y := 41; @inner($(dst), y) } }
main :: fn(sys: *System) -> int {
    r := 0
    @outer(r)
    _ = fmt.print(sys.stdout, "%\n", r)
    return 0
}
