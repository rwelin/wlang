// rules: generic.infer.later generic.infer.order
// kind: run
// once T is bound by the first argument, the second argument gets T as
// its expected type (so the literal 300 is a u16 and "1" would not do)
fmt :: import "std/fmt"
add :: fn(a: $T, b: T) -> T { return a + b }
main :: fn(sys: *System) -> int {
    x : u16 = 1000
    r := add(x, 300)
    _ = fmt.print(sys.stdout, "% %\n", r, type_name(type_of(r)))
    f := add(1.5, 2)
    _ = fmt.print(sys.stdout, "% %\n", f, type_name(type_of(f)))
    return 0
}
