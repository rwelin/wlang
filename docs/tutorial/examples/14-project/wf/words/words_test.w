check :: import "std/check"

test "words are runs of letters" {
    it := words("Don't panic—the café's open, 24/7!")
    expected := [_]string.{ "Don't", "panic—the", "café's", "open", "24", "7" }
    for want in expected {
        @check.eq(unwrap(next(&it)), want)
    }
    @check.eq(next(&it) == none, true)
}

test "counting ignores case" (sys: *System) {
    c := counter(sys.alloc)
    defer release(&c)
    @check.eq(add_text(&c, "The cat saw the other cat. THE END"), ok)
    @check.eq(total(&c), 8)
    @check.eq(count(&c, "the"), 3)
    @check.eq(count(&c, "cat"), 2)
    @check.eq(count(&c, "dog"), 0)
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
