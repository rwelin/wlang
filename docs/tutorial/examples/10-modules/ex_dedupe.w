fmt  :: import "std/fmt"
list :: import "std/list"
map  :: import "std/map"

// The words of xs without repeats, in the order they first appear.
// The result is a list from a; release it with list.release.
dedupe :: fn(a: *Allocator, xs: []string) -> (list.List(string), Error) {
    seen: map.Map(string, bool, map.STRING) = map.init(a)    // a set: only the keys matter
    defer map.release(&seen)
    out: list.List(string) = list.init(a)
    for x in xs {
        if map.has(&seen, x) { continue }
        err := map.put(&seen, x, true)
        if err == ok { err = list.push(&out, x) }
        if err != ok {
            list.release(&out)
            return _, err
        }
    }
    return out, ok
}

main :: fn(sys: *System) -> int {
    xs := [_]string.{ "b", "a", "b", "c", "a" }
    ys := dedupe(sys.alloc, xs[..]) else { return 1 }
    defer list.release(&ys)
    for y in list.items(&ys) {
        _ = fmt.print(sys.stdout, "% ", y)
    }
    _ = fmt.print(sys.stdout, "\n")
    return 0
}
