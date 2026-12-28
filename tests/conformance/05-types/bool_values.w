// rules: type.bool.values type.bool.ops expr.order.short
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    t := true
    f := false
    _ = fmt.print(sys.stdout, "% % % %\n", cast(int, t), cast(u8, f), !t, t && !f)
    _ = fmt.print(sys.stdout, "% % %\n", size_of(bool), f || t, t == !f)
    return 0
}
