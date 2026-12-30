// A use-site name in spliced code is checked from the invoking module.
lib :: import "lib"
main :: fn(sys: *System) -> int {
    return @lib.peek(lib.factor)
}
