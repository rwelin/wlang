// Clock.sleep and the clocks on the real runtime.
time :: import "std/time"
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    c := sys.clock
    t0 := time.monotonic_ns(c)
    err := time.sleep(c, 20 * time.MS)
    dt := time.since(c, t0)
    _ = fmt.print(sys.stdout, "sleep: % %\n", error_name(err), dt >= 20 * time.MS && dt < 10 * time.S)
    now := time.from_unix_ns(time.wall_ns(c), 0)
    _ = fmt.print(sys.stdout, "wall: % %\n", now.date.year >= 2024, time.valid(now))
    return 0
}
