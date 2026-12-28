// rules: type.distinct.new expr.conv.cast_identity
// kind: run
fmt :: import "std/fmt"
Id :: distinct u32
Meters :: distinct f64
main :: fn(sys: *System) -> int {
    a : Id = 7
    b := a + 1
    z : Id
    m : Meters = 2.5
    _ = fmt.print(sys.stdout, "% % % %\n", cast(u32, b), cast(u32, z), size_of(Id), cast(f64, m * 2.0))
    c := cast(Id, cast(u32, 4000000000))
    _ = fmt.print(sys.stdout, "% %\n", cast(u32, c), b > a)
    return 0
}
