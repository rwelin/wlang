// rules: limit.rt.calls limit.rt.frames mem.box.exhausted
// kind: run
// the minimums of limit.rt.calls and limit.rt.frames work: 10 000 nested
// calls, 10 000 nested invocations with boxed locals, and 60 MiB of boxes
fmt :: import "std/fmt"
plain :: fn(n: int) -> int {
    if n == 0 { return 0 }
    return plain(n - 1) + 1
}
boxed :: fn(n: int) -> int {
    x := n
    p := &x
    if n == 0 { return p.* }
    return boxed(n - 1) + 1
}
MIB :: 1024 * 1024
big :: fn(n: int) -> int {
    b: [15 * MIB]u8
    s := b[..]          // boxes b: 15 MiB of the frame region
    s[n] = 1
    if n == 0 { return cast(int, s[0]) }
    return big(n - 1) + cast(int, s[n])
}
main :: fn(sys: *System) -> int {
    // main and 9 999 invocations of each: 10 000 nested calls
    _ = fmt.print(sys.stdout, "% % %\n", plain(9998), boxed(9998), big(3))
    return 0
}
