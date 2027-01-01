fmt :: import "std/fmt"

// The number of primes below n, by trial division.
count_primes :: fn(n: int) -> int {
    count := 0
    for k in 2..n {
        prime := true
        d := 2
        while d * d <= k {
            if k % d == 0 {
                prime = false
                break
            }
            d += 1
        }
        if prime { count += 1 }
    }
    return count
}

main :: fn(sys: *System) -> int {
    limits := [_]int.{ 10, 1000, 100_000 }
    for n in limits {
        _ = fmt.print(sys.stdout, "% primes below %\n", count_primes(n), n)
    }
    audit(count_primes(10) == 4)
    xs := [_]int.{ 1, 2, 3 }
    return xs[len(sys.args) + 2]        // traps when run without arguments
}
