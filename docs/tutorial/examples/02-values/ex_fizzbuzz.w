fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    for n in 1..16 {
        switch n % 15 {
        case 0:           _ = fmt.print(sys.stdout, "FizzBuzz ")
        case 3, 6, 9, 12: _ = fmt.print(sys.stdout, "Fizz ")
        case 5, 10:       _ = fmt.print(sys.stdout, "Buzz ")
        else:             _ = fmt.print(sys.stdout, "% ", n)
        }
    }
    _ = fmt.print(sys.stdout, "\n")
    return 0
}
