fmt :: import "std/fmt"

LIMIT :: 1000              // a constant; its type is int
MASK : u8 : 0b1111_0000    // a constant with a declared type

main :: fn(sys: *System) -> int {
    count := 0             // a variable; its type, int, is inferred
    ratio : f64 = 0.75     // a variable with a declared type
    total : u32            // no initialiser: the zero value
    letter := 'W'          // a rune, a Unicode scalar value
    done := false
    count += LIMIT / 3
    total = cast(u32, count) * 2
    _ = fmt.print(sys.stdout, "count=% ratio=% total=% letter=% done=% mask=%\n",
                  count, ratio, total, letter, done, MASK)
    return 0
}
