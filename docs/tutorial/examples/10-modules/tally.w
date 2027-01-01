fmt  :: import "std/fmt"
list :: import "std/list"
map  :: import "std/map"
sort :: import "std/sort"
str  :: import "std/str"

main :: fn(sys: *System) -> int {
    text := "the cat and the dog and the bird"

    // word -> count; the keys are views of text, which outlives the map
    counts: map.Map(string, int, map.STRING) = map.init(sys.alloc)
    defer map.release(&counts)
    // the distinct words, in the order they first appear
    words: list.List(string) = list.init(sys.alloc)
    defer list.release(&words)

    total := 0
    it := str.fields(text)
    while w := str.fields_next(&it) {
        total += 1
        if n := map.get_ptr(&counts, w) {
            n.* += 1                                 // a pointer into the map
            continue
        }
        if map.put(&counts, w, 1) != ok { return 1 }
        if list.push(&words, w) != ok { return 1 }
    }
    _ = fmt.print(sys.stdout, "% words, % distinct, the first is \"%\"\n",
                  total, map.count(&counts), list.get(&words, 0))

    sort.sort(list.items(&words), sort.less_string)  // sorts the list in place
    for w in list.items(&words) {
        _ = fmt.print(sys.stdout, "% %\n", fmt.pad(-6, w), unwrap(map.get(&counts, w)))
    }
    return 0
}
