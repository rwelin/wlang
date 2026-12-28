// rules: stmt.defer.scope stmt.defer.reached stmt.defer.return_order
// kind: run
fmt :: import "std/fmt"
io :: import "std/io"
W :: io.Writer
f :: fn(w: *W, n: int) -> int {
    defer _ = fmt.print(w, "f exit %\n", n)
    if n > 1 {
        defer _ = fmt.print(w, "inner defer\n")
        return n * 10
    }
    return n
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    defer _ = io.write_str(w, "main end\n")
    {
        defer _ = io.write_str(w, "block 1\n")
        defer _ = io.write_str(w, "block 2\n")
        _ = io.write_str(w, "in block\n")
    }
    for i in 0..3 {
        defer _ = fmt.print(w, "iter % done\n", i)
        if i == 1 { continue }
        if i == 2 { break }
        _ = fmt.print(w, "iter %\n", i)
    }
    _ = fmt.print(w, "% %\n", f(w, 1), f(w, 2))
    x := 1
    defer {
        x += 1
        _ = fmt.print(w, "x was %\n", x)
    }
    x = 5
    return 0
}
