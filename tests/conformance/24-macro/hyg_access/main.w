// A macro's quote may name the private declarations of its own module;
// the invoking module cannot.
fmt :: import "std/fmt"
lib :: import "lib"
main :: fn(sys: *System) -> int {
    p := @lib.make_point(3)
    _ = fmt.print(sys.stdout, "% %\n", @lib.scaled(2), p.x)
    return 0
}
