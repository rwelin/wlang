// The examples of std/prof, shown in its reference (std/STYLE.md §11).
prof :: import "std/prof"

sum :: fn(xs: []int) -> int {
    s := 0
    @prof.zone("sum") {
        for x in xs { s += x }
        @prof.count("sum.items", len(xs))
    }
    return s
}

test "example: prof.zone" {
    xs := [3]int.{ 1, 2, 3 }
    assert(sum(xs[..]) == 6)
}

square :: @prof.zoned("square", fn(x: int) -> int { return x * x })

test "example: prof.zoned" {
    @prof.count("squares")
    assert(square(4) == 16)
}
