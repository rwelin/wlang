// A selection lib.X of a name that lib's module-scope invocation declares
// waits for that expansion, wherever the invocation is.
fmt :: import "std/fmt"
lib :: import "lib"
K :: lib.answer() + 1
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", K)
    return 0
}
