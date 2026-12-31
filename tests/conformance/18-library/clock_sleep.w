// rules: core.clock.sleep core.cap.optional
// kind: run
// the runtime's Clock.sleep waits at least the time asked for
fmt :: import "std/fmt"
time :: import "std/time"
main :: fn(sys: *System) -> int {
    t0 := time.monotonic_ns(sys.clock)
    e := time.sleep(sys.clock, 30 * time.MS)
    _ = fmt.print(sys.stdout, "% %\n", error_name(e), time.since(sys.clock, t0) >= 30 * time.MS)
    u := time.unsupported(to_any(&t0))
    _ = fmt.print(sys.stdout, "%\n", error_name(time.sleep(&u, 1)))
    return 0
}
