// rules: err.detail.form err.detail.bind err.detail.value stmt.define.multi expr.call.results
// kind: run
// the same call bound with N and with N+1 left elements; the detail is
// the zero value when the error is ok
fmt :: import "std/fmt"
Bad :: error "bad"
Info :: struct { pub line: int; pub word: string }
parse :: fn(x: int) -> (int, Error(Info)) {
    if x < 0 { return _, Bad, Info.{ line = 7, word = "negative" } }
    return x * 2, ok
}
check :: fn(x: int) -> Error(Info) {
    if x > 10 { return Bad, Info.{ line = 9, word = "big" } }
    return ok
}
main :: fn(sys: *System) -> int {
    a, err := parse(4)
    _ = fmt.print(sys.stdout, "% %\n", a, err)
    b, err2, info := parse(-1)
    _ = fmt.print(sys.stdout, "% % % %\n", b == 0, err2, info.line, info.word)
    c, err3, info3 := parse(5)
    _ = fmt.print(sys.stdout, "% % % \"%\"\n", c, err3, info3.line, info3.word)
    e := check(11)
    e2, i2 := check(11)
    e3, i3 := check(1)
    _ = fmt.print(sys.stdout, "% % % % % %\n", e, e2, i2.line, i2.word, e3, i3.line)
    return 0
}
