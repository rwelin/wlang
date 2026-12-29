fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "*int %, []u8 %, string %, any %\n",
        size_of(*int), size_of([]u8), size_of(string), size_of(any))
    _ = fmt.print(sys.stdout, "?*int %, ?int %\n", size_of(?*int), size_of(?int))
    return 0
}
