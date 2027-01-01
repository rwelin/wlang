// benchmark: slice indexing (bounds and generation checks) in loops
fmt :: import "std/fmt"
mem :: import "std/mem"
main :: fn(sys: *System) -> int {
    n := 2000000
    total := 0
    for round in 0..5 {
        flags: []bool
        flags, err := mem.make(sys.alloc, n + 1)
        if err != ok { return 1 }
        count := 0
        for i in 2..n + 1 { flags[i] = true }
        for i in 2..n + 1 {
            if flags[i] {
                count += 1
                j := i * i
                while j <= n { flags[j] = false; j += i }
            }
        }
        total += count + round
        mem.free_slice(sys.alloc, flags)
    }
    _ = fmt.print(sys.stdout, "primes: %\n", total)
    return 0
}
