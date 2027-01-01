fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    p : u32 = 1
    k := 0
    while true {
        next, fits := mul_checked(p, 3)
        if !fits {
            break
        }
        p = next
        k += 1
    }
    _ = fmt.print(sys.stdout, "3^% = % is the largest power of 3 in a u32\n", k, p)
    return 0
}
