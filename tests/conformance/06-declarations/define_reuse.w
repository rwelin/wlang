// rules: stmt.define.reuse stmt.define.multi stmt.define.new
// kind: run
fmt :: import "std/fmt"
two :: fn(k: int) -> (int, Error) { return k * 2, ok }
main :: fn(sys: *System) -> int {
    a, err := two(1)
    b, err := two(a)         // err is reassigned, b is new
    _ = fmt.print(sys.stdout, "% % %\n", a, b, err)
    return 0
}
