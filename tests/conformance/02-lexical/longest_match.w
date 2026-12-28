// rules: lex.token.longest lex.punct.dot
// kind: run
fmt :: import "std/fmt"
P :: struct { x: int }
main :: fn(sys: *System) -> int {
    a := 6
    b := 2
    a +%= 1       // "+%=" is one token
    c := a<<b>>1  // "<<" and ">>"
    p := P.{x = 3}  // ".{" is one token
    q := &p
    r := q.*.x      // ".*" then "."
    s := [4]int.{1, 2, 3, 4}
    t := s[1..3]    // ".." is one token
    _ = fmt.print(sys.stdout, "% % % % %\n", a, c, r, len(t), a!=b)
    return 0
}
