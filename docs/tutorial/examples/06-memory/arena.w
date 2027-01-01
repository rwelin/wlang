fmt  :: import "std/fmt"
list :: import "std/list"
mem  :: import "std/mem"

// Collects the lengths of the words of a line, in memory from a.
word_lengths :: fn(a: *Allocator, line: string) -> (list.List(int), Error) {
    lengths: list.List(int) = list.init(a)
    n := 0
    for c in line {
        if c == ' ' {
            if n > 0 {
                err := list.push(&lengths, n)
                if err != ok { return _, err }
            }
            n = 0
        } else {
            n += 1
        }
    }
    if n > 0 {
        err := list.push(&lengths, n)
        if err != ok { return _, err }
    }
    return lengths, ok
}

main :: fn(sys: *System) -> int {
    lines := [_]string.{ "the quick brown fox", "jumps over", "the lazy dog" }
    ar := mem.arena(sys.alloc, 4096)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)

    first : []int
    for line, i in lines {
        lengths, err := word_lengths(&a, line)
        if err != ok { return 1 }
        _ = fmt.print(sys.stdout, "% words, the first has % letters\n",
                      list.count(&lengths), list.get(&lengths, 0))
        if i == 0 { first = list.items(&lengths) }
        mem.arena_reset(&ar)       // frees everything from this line at once
    }
    _ = fmt.print(sys.stdout, "%\n", first[0])
    return 0
}
