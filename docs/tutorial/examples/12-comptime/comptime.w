fmt :: import "std/fmt"

// An ordinary function: the sieve of Eratosthenes.
sieve :: fn() -> [100]bool {
    composite : [100]bool
    composite[0], composite[1] = true, true
    for i in 2..100 {
        if !composite[i] {
            j := i * i
            while j < 100 {
                composite[j] = true
                j += i
            }
        }
    }
    return composite
}

count_false :: fn(xs: [100]bool) -> int {
    n := 0
    for x in xs {
        if !x { n += 1 }
    }
    return n
}

fib :: fn(n: int) -> int {
    if n < 2 { return n }
    return fib(n - 1) + fib(n - 2)
}

COMPOSITE :: sieve()                    // computed while compiling
PRIMES    :: count_false(COMPOSITE)

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% primes below 100; 97 is prime: %\n", PRIMES, !COMPOSITE[97])
    _ = fmt.print(sys.stdout, "fib(25) = %\n", #run fib(25))
    n := 20
    _ = fmt.print(sys.stdout, "fib(%) = %\n", n, fib(n))        // at run time
    return 0
}
