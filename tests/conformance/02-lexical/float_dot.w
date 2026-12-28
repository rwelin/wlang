// rules: lex.float.dot
// kind: run
fmt :: import "std/fmt"
P :: struct { x: int }
main :: fn(sys: *System) -> int {
    n := 3
    t := 0
    for i in 0..n { t += i }       // 0..n lexes as 0 .. n
    xs := [3]int.{ 5, 6, 7 }
    s := xs[1..]
    _ = fmt.print(sys.stdout, "% % % %\n", t, len(s), 2.5, 0.125)
    return 0
}
