// The examples of std/random, shown in its reference (std/STYLE.md §11).
random :: import "std/random"

test "example: random" (sys: *System) {
    // a generator seeded from the system, for many numbers
    g, err := random.gen_from(sys.random)
    assert(err == ok)
    die := random.range(&g, 1, 7)
    assert(die >= 1 && die <= 6)
}

test "example: random.gen" {
    // the same seed gives the same numbers
    g := random.gen(42)
    h := random.gen(42)
    x := random.next(&g)
    y := random.next(&h)
    assert(x == y)
    cards := [5]int.{ 1, 2, 3, 4, 5 }
    random.shuffle(&g, cards[..])
    sum := 0
    for c in cards { sum += c }
    assert(sum == 15)
}

test "example: random.gen_random" {
    // a deterministic Random for code that takes one
    g := random.gen(7)
    r := random.gen_random(&g)
    x, err := random.bits64(&r)
    h := random.gen(7)
    y := random.next(&h)
    assert(err == ok && x == y)
}
