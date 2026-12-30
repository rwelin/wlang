// The examples of std/time, shown in its reference (std/STYLE.md §11).
time :: import "std/time"

test "example: time" (sys: *System) {
    t0 := time.monotonic_ns(sys.clock)
    sum := 0
    for i in 0..1000 { sum += i }
    elapsed := time.monotonic_ns(sys.clock) - t0
    assert(sum == 499500 && elapsed >= 0)
}
