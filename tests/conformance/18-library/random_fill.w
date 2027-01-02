// rules: core.random.fill core.system.random
// kind: run
// sys.random fills every byte; two fills differ; std/random's fill and a
// generator seeded from sys.random
fmt :: import "std/fmt"
random :: import "std/random"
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
    c: [32]u8
    d: [32]u8
    e3 := random.fill(sys.random, c[..])
    e4 := random.fill(sys.random, d[..])
    nsame := 0
    zero := 0
    for i in 0..32 {
        if c[i] == d[i] { nsame += 1 }
        if c[i] == 0 { zero += 1 }
    }
    _ = fmt.print(sys.stdout, "random.fill: % % % %\n", error_name(e3), error_name(e4), nsame < 32, zero < 32)
    g, e5 := random.gen_from(sys.random)
    x := random.below(&g, 10)
    _ = fmt.print(sys.stdout, "gen_from: % %\n", error_name(e5), x < 10)
    return 0
}
