// The Random capability on the real runtime: bytes from the system.
random :: import "std/random"
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    a: [32]u8
    b: [32]u8
    e1 := random.fill(sys.random, a[..])
    e2 := random.fill(sys.random, b[..])
    same := 0
    zero := 0
    for i in 0..32 {
        if a[i] == b[i] { same += 1 }
        if a[i] == 0 { zero += 1 }
    }
    _ = fmt.print(sys.stdout, "fill: % % % %\n", error_name(e1), error_name(e2), same < 32, zero < 32)
    g, e3 := random.gen_from(sys.random)
    x := random.below(&g, 10)
    _ = fmt.print(sys.stdout, "gen_from: % %\n", error_name(e3), x < 10)
    return 0
}
