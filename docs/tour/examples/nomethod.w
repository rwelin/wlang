list :: import "std/list"

main :: fn(sys: *System) -> int {
    l := list.init(int, sys.alloc)
    l.push(3)
    return 0
}
