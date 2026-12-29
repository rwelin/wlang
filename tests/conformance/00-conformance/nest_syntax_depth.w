// rules: limit.nest.syntax limit.nest.depth
// kind: run
// Nesting exactly at the minimum limit of 256 levels (limit.nest.depth): the
// literal 0 is inside main's function literal (1), its body (2), 100 blocks,
// 40 call argument lists, 40 prefix '-' each applied to a parenthesis (80) and
// 34 index brackets: depth 256. The type int in z's declaration is inside 254
// slice type prefixes in main's body: depth 256.
fmt :: import "std/fmt"
id :: fn(x: int) -> int { return x }
main :: fn(sys: *System) -> int {
    a : [1]int
    y := 1
    z : [][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][][]int
    if len(z) != 0 { return 1 }
    { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { { 
    y = id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(id(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(-(a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[0]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))
    } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } } 
    _ = fmt.print(sys.stdout, "%\n", y)
    return 0
}
