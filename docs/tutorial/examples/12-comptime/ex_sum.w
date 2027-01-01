fmt :: import "std/fmt"

// The sum of xs, for any integer or float type.
sum :: fn(xs: []$T) -> T
    requires type_info(T).integer != none || type_info(T).float != none
{
    total : T
    for x in xs { total += x }
    return total
}

main :: fn(sys: *System) -> int {
    bytes := [_]u8.{ 1, 2, 3 }
    floats := [_]f64.{ 0.5, 0.25 }
    _ = fmt.print(sys.stdout, "% %\n", sum(bytes[..]), sum(floats[..]))
    return 0
}
