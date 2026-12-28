// rules: type.enum.values type.enum.closed type.enum.select type.enum.ops
// kind: run
fmt :: import "std/fmt"
E :: enum u8 { a = 3; b; c = 10; d }
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % %\n", cast(int, E.a), cast(int, E.b), cast(int, E.c), cast(int, E.d))
    x : E = .c
    y := cast(E, 4)
    _ = fmt.print(sys.stdout, "% % % %\n", x == E.c, y == .b, x != y, x)
    return 0
}
