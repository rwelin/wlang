sum :: fn(xs: []$T) -> T
    requires type_info(T).integer != none || type_info(T).float != none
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
