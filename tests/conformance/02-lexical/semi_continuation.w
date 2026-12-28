// rules: lex.semi.only lex.semi.insert
// kind: run
// a line that ends in an operator, ",", "(", "[", "{", ".{" or ":"
// continues on the next line
fmt :: import "std/fmt"
P :: struct { x: int; y: int }
add :: fn(a: int,
          b: int,) -> int {
    return a +
        b
}
main :: fn(sys: *System) -> int {
    p := P.{
        x = 1,
        y = add(
            2,
            3,
        ),
    }
    xs := [
        3]int.{ 1, 2, 3 }
    v :
        int = 4
    ok1 := p.x == 1 &&
        p.y == 5
    _ = fmt.print(sys.stdout, "% % % %\n", p.x, p.y, len(xs), v)
    _ = fmt.print(sys.stdout, "%\n", ok1)
    return 0
}
