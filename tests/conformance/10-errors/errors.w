// rules: err.model.value err.name.builtin fn.placeholder.where stmt.switch.types
// kind: run
fmt :: import "std/fmt"
TooBig :: error "value is too big"
Negative :: error "value is negative"
check :: fn(x: int) -> (int, Error) {
    if x < 0 { return _, Negative }
    if x > 100 { return _, TooBig }
    return x * 2, ok
}
chain :: fn(x: int) -> (int, Error) {
    v, err := check(x)
    if err != ok { return _, err }
    return v + 1, ok
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    for x in [3]int.{ 5, -1, 500 } {
        v, err := chain(x)
        switch err {
        case ok: _ = fmt.print(w, "ok %\n", v)
        case Negative: _ = fmt.print(w, "negative: %\n", error_message(err))
        else: _ = fmt.print(w, "% (%)\n", error_name(err), error_message(err))
        }
    }
    return 0
}
