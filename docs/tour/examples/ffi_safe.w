c :: import "std/c"
c_abs :: #foreign "abs" unsafe fn(x: c.int) -> c.int

main :: fn(sys: *System) -> int {
    return cast(int, c_abs(-3))
}
