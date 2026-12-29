// rules: err.detail.form err.detail.type err.detail.forward generic.param.explicit
// kind: run
// a generic wrapper over the detail type, instantiated with a struct and
// with NoDetail (a plain function)
fmt :: import "std/fmt"
Bad :: error "bad"
D :: struct { pub tries: int }
retry :: fn($T: type, $D: type, n: int, data: any, f: fn(data: any) -> (T, Error(D))) -> (T, Error(D))
    requires n >= 1
{
    i := 1
    while true {
        v, err, info := f(data)
        if err == ok || i == n { return v, err, info }
        i += 1
    }
}
Count :: struct { n: int }
flaky :: fn(data: any) -> (int, Error(D)) {
    c := from_any(Count, data)
    c.n += 1
    if c.n < 3 { return _, Bad, D.{ tries = c.n } }
    return c.n * 100, ok
}
never :: fn(data: any) -> (int, Error(D)) {
    c := from_any(Count, data)
    c.n += 1
    return _, Bad, D.{ tries = c.n }
}
plain :: fn(data: any) -> (int, Error) {
    c := from_any(Count, data)
    c.n += 1
    return _, Bad
}
main :: fn(sys: *System) -> int {
    c := Count.{}
    v, err, d := retry(int, D, 5, to_any(&c), flaky)
    _ = fmt.print(sys.stdout, "% % %\n", v, err, d.tries)
    c.n = 0
    _, err, d = retry(int, D, 2, to_any(&c), never)
    _ = fmt.print(sys.stdout, "% %\n", err, d.tries)
    c.n = 0
    _, err = retry(int, NoDetail, 4, to_any(&c), plain)
    _ = fmt.print(sys.stdout, "% %\n", err, c.n)
    return 0
}
