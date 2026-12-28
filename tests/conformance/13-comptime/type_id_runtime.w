// rules: ct.type_id generic.any.ids
// kind: run
// type ids are nonzero, distinct per type and equal for one type
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a := type_id(int)
    b := type_id(string)
    x := 1
    _ = fmt.print(sys.stdout, "% % % %\n", a != 0, a != b, any_id(to_any(&x)) == a, type_id(i64) == a)
    return 0
}
