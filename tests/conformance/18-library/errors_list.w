// rules: std.errors.list std.errors.show
// kind: run
// A List records errors in the caller's storage, counts those that do not
// fit, returns the first, and shows each on its own line with its causes.
errors :: import "std/errors"
fmt    :: import "std/fmt"

Missing :: error "missing field"
BadPort :: error "bad port"
Field :: struct { pub name: string; pub cause: errors.Cause(int) }

validate :: fn(port: int, host: string, errs: *errors.List(Field)) -> Error {
    if port == 0 { errors.add(errs, BadPort, .{ name = "port", cause = .{ err = Missing, d = 0 } }) }
    if host == "" { errors.add(errs, Missing, .{ name = "host" }) }
    if host == "" { errors.add(errs, Missing, .{ name = "host2" }) }
    return errors.first(errs)
}

main :: fn(sys: *System) -> int {
    o := fmt.out(sys.stdout)
    ow := fmt.out_writer(&o)
    buf: [2]errors.Cause(Field)
    errs := errors.list(buf[..])
    fmt.put(&o, "% %\n", errors.first(&errs), errs.n)
    err := validate(0, "", &errs)
    fmt.put(&o, "% % %\n", err, errs.n, errs.dropped)
    _ = errors.show_list(&ow, &errs)
    fmt.put(&o, "\n")
    one: [1]errors.Cause(Field)
    l1 := errors.list(one[..])
    err = validate(1, "h", &l1)
    fmt.put(&o, "% %\n", err, l1.n)
    _ = errors.show_list(&ow, &l1)
    fmt.put(&o, "|\n")
    if fmt.out_error(&o) != ok { return 1 }
    return 0
}
