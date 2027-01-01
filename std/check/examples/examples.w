// The examples of std/check, shown in its reference (std/STYLE.md §11).
check :: import "std/check"

sq :: fn(x: int) -> int { return x * x }

test "example: check.eq" {
    @check.eq(sq(3), 9)
}

test "example: check.near" {
    @check.near(0.1 + 0.2, 0.3, 1e-12)
}

test "example: check.contains" {
    names := [3]string.{ "a", "main", "b" }
    @check.contains(names, "main")
}

pair :: fn(x: int, want: int) { @check.eq(sq(x), want) }
scaled :: fn(k: int, x: int, want: int) { @check.eq(k * x, want) }

test "example: check.table" {
    @check.table(pair,
        .{ 2, 4 },
        .{ -3, 9 })
    // a call as f: scaled(10, 2, 20) and scaled(10, -3, -30)
    @check.table(scaled(10),
        .{ 2, 20 },
        .{ -3, -30 })
}

first :: fn(xs: []int) -> ?int {
    if len(xs) == 0 { return none }
    return xs[0]
}

test "example: check.is_none" {
    @check.is_none(first([]int.{}))
}

test "example: check.is_some" {
    xs := [1]int.{ 7 }
    @check.is_some(first(xs[..]))
}
