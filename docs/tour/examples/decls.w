fmt :: import "std/fmt"

MAX_USERS :: 100            // constant, type int
MASK : u8 : 0b1111_0000     // typed constant
GREETING :: "hi"            // string constant

main :: fn(sys: *System) -> int {
    count := 0              // variable, type inferred (int)
    ratio : f64 = 0.5       // variable with a declared type
    flags : u32             // zero-initialised
    small : u8 = ~0         // the untyped literal takes u8: 255
    c := 'a' + 1            // untyped CHAR + INT defaults to int: 98
    count += MAX_USERS
    _ = fmt.print(sys.stdout, "% % % % % % %\n", count, ratio, flags, small, c, MASK, GREETING)
    return 0
}
