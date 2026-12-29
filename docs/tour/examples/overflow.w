fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    a : u8 = 250
    b := a +% 10                       // wrapping: 4
    c, fits := add_checked(a, 10)      // (4, false)
    _ = fmt.print(sys.stdout, "% % %\n", b, c, fits)
    d := a + 10                        // traps
    _ = fmt.print(sys.stdout, "%\n", d)
    return 0
}
