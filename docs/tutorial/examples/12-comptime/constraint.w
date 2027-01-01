largest :: fn(xs: []$T) -> T
    requires len(xs) > 0
    requires type_info(T).integer != none || type_info(T).float != none
{
    best := xs[0]
    for x in xs {
        if x > best { best = x }
    }
    return best
}

main :: fn(sys: *System) -> int {
    names := [_]string.{ "b", "a" }
    s := largest(names[..])
    return 0
}
