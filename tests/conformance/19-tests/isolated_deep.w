// rules: test.run.isolated
// kind: test
// after a test that overflows the call stack and one that exhausts the
// frame region, the next test gets a fresh call stack and frame region:
// it can nest 9 000 calls with boxed locals again
down :: fn(n: int) -> int {
    if n == 0 { return 0 }
    return down(n + 1) + 1
}
boxed :: fn(n: int) -> int {
    x := n
    p := &x
    if n == 0 { return p.* }
    return boxed(n - 1) + 1
}
region :: fn(n: int) -> int {
    big: [100000]int
    s := big[..]
    s[n % 100000] = n
    if n == 0 { return s[0] }
    return region(n - 1) + 1
}
test "overflows the stack" {
    n := down(1)
    assert(n > 0)
}
test "deep after the overflow" {
    n := boxed(9000)
    assert(n == 9000)
}
test "exhausts the frame region" {
    n := region(1000)
    assert(n > 0)
}
test "deep after the region" {
    n := boxed(9000)
    assert(n == 9000)
}
