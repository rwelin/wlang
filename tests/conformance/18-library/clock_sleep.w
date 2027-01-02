// rules: core.clock.sleep core.cap.optional
// kind: run
// the runtime's Clock.sleep waits at least the time asked for (and not
// 10 s); the wall clock is a valid time after 2024
fmt :: import "std/fmt"
time :: import "std/time"
main :: fn(sys: *System) -> int {
    t0 := time.monotonic_ns(sys.clock)
    e := time.sleep(sys.clock, 30 * time.MS)
    dt := time.since(sys.clock, t0)
    _ = fmt.print(sys.stdout, "% % %\n", error_name(e), dt >= 30 * time.MS, dt < 10 * time.S)
    u := time.unsupported(to_any(&t0))
    _ = fmt.print(sys.stdout, "%\n", error_name(time.sleep(&u, 1)))
    now := time.from_unix_ns(time.wall_ns(sys.clock), 0)
    _ = fmt.print(sys.stdout, "wall: % %\n", now.date.year >= 2024, time.valid(now))
    return 0
}
