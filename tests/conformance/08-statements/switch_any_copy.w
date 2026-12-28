// rules: stmt.switch.any generic.any.from
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    x := 5
    a := to_any(&x)
    switch a {
    case int(v):
        x = 6                  // v is a copy taken at the case
        _ = fmt.print(sys.stdout, "% %\n", v, x)
    case string, bool:
        _ = fmt.print(sys.stdout, "string or bool\n")
    else:
    }
    return 0
}
