sum :: fn(xs: []$T) -> T
    requires type_kind(T) == .integer || type_kind(T) == .float
{
    total : T = 0
    for x in xs { total += x }
    return total
}

main :: fn(sys: *System) -> int {
    words := [_]string.{ "a", "b" }
    s := sum(words[..])
    return 0
}
