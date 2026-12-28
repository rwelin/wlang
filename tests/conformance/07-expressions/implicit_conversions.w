// rules: expr.conv.implicit expr.assignable type.opt.wrap
// kind: run
fmt :: import "std/fmt"
take :: fn(o: ?string) -> string {
    if s := o { return s }
    return "none"
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % %\n", take("x"), take(none), take(.{}))
    return 0
}
