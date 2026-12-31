// rules: ct.registry.def ct.registry.order ct.registry.opaque
// kind: run
// The keys of a registry are those of every static_id in checked code,
// executed or not, without duplicates, in byte-wise order; ids compare
// with == and name their keys.
fmt :: import "std/fmt"
Color :: struct {}
Other :: struct {}
never :: fn() -> StaticId { return static_id(Color, "zz") }
pick :: fn($T: type) -> StaticId { return static_id(Color, type_name(T)) }
main :: fn(sys: *System) -> int {
    a := static_id(Color, "red")
    b := static_id(Color, "blue")
    c := static_id(Color, "Red")
    d := static_id(Color, "red")
    _ = pick(int)
    for i in 0..static_count(Color) {
        _ = fmt.print(sys.stdout, "% %\n", i, static_key(static_at(Color, i)))
    }
    o := static_id(Other, "red")
    z: StaticId
    _ = fmt.print(sys.stdout, "% % % %\n", a == d, a != b, a == c, static_key(o) == static_key(a))
    _ = fmt.print(sys.stdout, "% % [%]\n", static_count(Other), a == static_at(Color, 3), static_key(z))
    return 0
}
