check :: import "std/check"

sq :: fn(x: int) -> int { return x * x }

test "squares" {
    @check.eq(sq(3), 9)
    @check.eq(sq(-4),  15)
}
