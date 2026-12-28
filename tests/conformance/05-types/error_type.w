// rules: type.error.repr err.model.value
// kind: run
fmt :: import "std/fmt"
Bad :: error "bad"
main :: fn(sys: *System) -> int {
    e : Error
    f := Bad
    _ = fmt.print(sys.stdout, "% % % % %\n", e == ok, f != ok, e, f, size_of(Error))
    switch f {
    case ok: _ = fmt.print(sys.stdout, "ok\n")
    case Bad: _ = fmt.print(sys.stdout, "bad\n")
    else: _ = fmt.print(sys.stdout, "else\n")
    }
    return 0
}
