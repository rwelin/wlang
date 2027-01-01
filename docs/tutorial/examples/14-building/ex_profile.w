fmt :: import "std/fmt"
prof :: import "std/prof"

// The number of primes below n, by trial division.
count_primes :: fn(n: int) -> int {
    found := 0
    @prof.zone("count_primes") {
        for k in 2..n {
            if is_prime(k) {
                found += 1
                @prof.count("primes")
            }
        }
    }
    return found
}

is_prime :: @prof.zoned("is_prime", fn(k: int) -> bool {
    d := 2
    while d * d <= k {
        @prof.count("divisions")
        if k % d == 0 { return false }
        d += 1
    }
    return true
})

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% primes below 100\n", count_primes(100))
    return 0
}
