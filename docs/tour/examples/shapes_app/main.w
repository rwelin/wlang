fmt :: import "std/fmt"
geo :: import "geo"

main :: fn(sys: *System) -> int {
    v := geo.add(geo.Vec.{ x = 1, y = 2 }, geo.Vec.{ x = 10, y = 20 })
    c : geo.Counter                  // zero value is always allowed
    geo.hit(&c)
    geo.hit(&c)
    _ = fmt.print(sys.stdout, "(%, %) hits=%\n", v.x, v.y, geo.hits(&c))
    return 0
}
