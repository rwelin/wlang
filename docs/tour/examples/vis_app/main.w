geo :: import "geo"

poke :: fn(c: *geo.Counter) {
    c.hits = 99
}

main :: fn(sys: *System) -> int {
    return geo.helper()
}
