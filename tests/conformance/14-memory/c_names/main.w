fmt :: import "std/fmt"
check :: import "check"
buf :: import "buf"
ck :: import "ck"
e :: import "e"
// W declarations whose names the C target must keep apart from the names
// of its prelude and runtime (stage0 bug 002)
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % %\n", check.block(1), check.ref(1), check.slice(1), check.t1_size(1))
    _ = fmt.print(sys.stdout, "% % % % %\n", buf.puts(1), buf.putc(1), ck.add_s64(1), e.add(1), e.mul(1))
    return 0
}
