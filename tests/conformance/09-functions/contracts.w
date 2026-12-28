// rules: fn.requires.eval fn.ensures.eval fn.old.where fn.ensures.error_fn assert.eval
// kind: run
fmt :: import "std/fmt"
Counter :: struct { n: int }
bump :: fn(c: *Counter, k: int) -> (r: int)
    requires k > 0
    ensures c.n == old(c.n) + k
    ensures r == c.n
{
    c.n += k
    return c.n
}
clamp :: fn(x: int, lo: int, hi: int) -> (r: int)
    requires lo <= hi
    ensures lo <= r && r <= hi
{
    return max(lo, min(x, hi))
}
parse :: fn(s: string) -> (v: int, err: Error)
    ensures v >= 0         // only checked when err == ok
{
    if len(s) == 0 { return -1, BadInput }
    return len(s), ok
}
BadInput :: error "bad input"
main :: fn(sys: *System) -> int {
    w := sys.stdout
    c := Counter.{}
    _ = fmt.print(w, "% %\n", bump(&c, 2), bump(&c, 3))
    _ = fmt.print(w, "% %\n", clamp(15, 0, 10), clamp(-5, 0, 10))
    v, err := parse("")
    _ = fmt.print(w, "% %\n", v, err)
    assert(c.n == 5)
    assert(c.n == 5, "count is %", c.n)
    audit(c.n > 0)
    return 0
}
