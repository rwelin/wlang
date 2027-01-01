list :: import "std/list"

main :: fn(sys: *System) -> int {
    l: list.List(int) = list.init(sys.alloc)
    l.push(3)
    return 0
}
