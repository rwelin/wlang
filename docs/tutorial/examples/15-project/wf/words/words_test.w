check   :: import "std/check"
testing :: import "std/testing"

test "words are runs of letters" {
    it := words("Don't panic—the café's open, 24/7!")
    expected := [_]string.{ "Don't", "panic", "the", "café's", "open", "24", "7" }
    for want in expected {
        @check.eq(unwrap(next(&it)), want)
    }
    @check.eq(next(&it) == none, true)
}

test "counting ignores case" (sys: *System) {
    c := counter(sys.alloc)
    defer release(&c)
    @check.eq(add_text(&c, "The cat saw the other cat. THE END, Ünïcode ünïcode"), ok)
    @check.eq(total(&c), 10)
    @check.eq(count(&c, "the"), 3)
    @check.eq(count(&c, "cat"), 2)
    @check.eq(count(&c, "dog"), 0)
    @check.eq(count(&c, "ünïcode"), 2)
}

test "top sorts by count, then alphabetically" (sys: *System) {
    c := counter(sys.alloc)
    defer release(&c)
    @check.eq(add_text(&c, "b a c b a b"), ok)
    top2, err := top(&c, sys.alloc, 2)
    @check.eq(err, ok)
    defer mem.free_slice(sys.alloc, top2)
    @check.eq(len(top2), 2)
    @check.eq(top2[0].word, "b")
    @check.eq(top2[1].word, "a")
    @check.eq(top2[1].count, 2)
}

sum_of_counts :: fn(c: *Counter) -> int {
    n := 0
    for e in list.items(&c.entries) { n += e.count }
    return n
}

// Every allocation add makes fails once: the counter must stay as it
// was, and nothing may leak.
test "add survives running out of memory" (sys: *System) {
    n := 0
    while true {
        f := testing.failing(sys.alloc, n)
        a := testing.failing_allocator(&f)
        c := counter(&a)
        err := add_text(&c, "one two one")
        if err == ok {
            @check.eq(total(&c), 3)
            release(&c)
            break
        }
        @check.eq(err, testing.OutOfMemory)
        @check.eq(sum_of_counts(&c), total(&c))      // still consistent
        release(&c)
        n += 1
    }
    @check.eq(n, 7)          // the run that succeeded made 7 allocations
}
