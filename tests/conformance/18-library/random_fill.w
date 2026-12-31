// rules: core.random.fill core.system.random
// kind: run
// sys.random fills every byte; two fills differ
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a: [64]u8
    b: [64]u8
    e1 := sys.random.fill(sys.random.data, a[..])
    e2 := sys.random.fill(sys.random.data, b[..])
    same := true
    for i in 0..64 {
        if a[i] != b[i] { same = false }
    }
    _ = fmt.print(sys.stdout, "% % %\n", error_name(e1), error_name(e2), same)
    return 0
}
