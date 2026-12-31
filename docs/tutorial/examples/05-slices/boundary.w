fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    s := "Grüße"
    for n in 1..5 {
        _ = fmt.print(sys.stdout, "first % bytes: %\n", n, s[..n])
    }
    return 0
}
