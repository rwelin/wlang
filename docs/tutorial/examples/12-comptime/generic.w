fmt :: import "std/fmt"

// $T is bound by matching the argument's type against []$T.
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

// A type function: called with a type and a size, it returns a new type.
Stack :: fn($T: type, $N: int) -> type
    requires N > 0
{
    return struct {
        items: [N]T
        count: int
    }
}

push :: fn(s: *Stack($T, $N), v: T)
    requires s.count < N
{
    s.items[s.count] = v
    s.count += 1
}

pop :: fn(s: *Stack($T, $N)) -> T
    requires s.count > 0
{
    s.count -= 1
    return s.items[s.count]
}

main :: fn(sys: *System) -> int {
    ints := [_]int.{ 3, 41, 7 }
    floats := [_]f64.{ 0.5, -2.0 }
    _ = fmt.print(sys.stdout, "% %\n", largest(ints[..]), largest(floats[..]))

    s : Stack(string, 2)
    push(&s, "first")
    push(&s, "second")
    _ = fmt.print(sys.stdout, "% then %\n", pop(&s), pop(&s))
    _ = fmt.print(sys.stdout, "% has % bytes\n", type_name(Stack(string, 2)), size_of(Stack(string, 2)))
    push(&s, "a")
    push(&s, "b")
    push(&s, "c")
    return 0
}
