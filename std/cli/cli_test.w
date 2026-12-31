// The tests of std/cli (std/STYLE.md §12).

table :: fn() -> [4]Flag {
    return [4]Flag.{
        Flag.{ name = "verbose", short = 'v', help = "more" },
        Flag.{ name = "out", short = 'o', value = "FILE", help = "output" },
        Flag.{ name = "jobs", value = "N", help = "jobs" },
        Flag.{ short = 'q', help = "quiet" },
    }
}

test "long and short forms" {
    f := table()
    args := [8]string.{ "-vv", "--verbose", "-ofirst", "--out", "second", "--jobs=8", "-qo", "third" }
    rest, err := parse(f[..], args[..])
    assert(err == ok && len(rest) == 0)
    assert(f[0].count == 3 && f[1].count == 3 && text(f[..], "out", "") == "third")
    assert(given(f[..], "q") && given(f[..], "o") && index(f[..], "x") == -1)
    n, e2 := int_value(f[..], "jobs", 1)
    assert(e2 == ok && n == 8)
}

test "operands end the flags" {
    f := table()
    args := [5]string.{ "-v", "a", "-q", "--", "b" }
    rest, err := parse(f[..], args[..])
    assert(err == ok && len(rest) == 4 && rest[0] == "a" && !given(f[..], "q"))
    args2 := [4]string.{ "-v", "--", "-q", "-" }
    rest2, err2 := parse(f[..], args2[..])
    assert(err2 == ok && len(rest2) == 2 && rest2[0] == "-q")
    args3 := [2]string.{ "-", "x" }
    rest3, _ := parse(f[..], args3[..])
    assert(len(rest3) == 2)
}

test "parse resets the table and uses defaults" {
    f := table()
    args := [1]string.{ "-v" }
    _, _ = parse(f[..], args[..])
    none_: []string
    _, err := parse(f[..], none_)
    assert(err == ok && !given(f[..], "verbose") && text(f[..], "out", "a.out") == "a.out")
    n, e2 := int_value(f[..], "jobs", -2)
    assert(e2 == ok && n == -2)
}

test "errors and their details" {
    f := table()
    a1 := [1]string.{ "--color" }
    _, e1, d1 := parse(f[..], a1[..])
    assert(e1 == UnknownFlag && d1.arg == "--color" && d1.flag == "")
    a2 := [1]string.{ "-vx" }
    _, e2, d2 := parse(f[..], a2[..])
    assert(e2 == UnknownFlag && d2.arg == "-vx")
    a3 := [1]string.{ "--out" }
    _, e3, d3 := parse(f[..], a3[..])
    assert(e3 == MissingValue && d3.flag == "out")
    a4 := [1]string.{ "-o" }
    _, e4, _ := parse(f[..], a4[..])
    assert(e4 == MissingValue)
    a5 := [1]string.{ "--verbose=yes" }
    _, e5, d5 := parse(f[..], a5[..])
    assert(e5 == InvalidValue && d5.arg == "yes" && d5.flag == "verbose")
    a6 := [1]string.{ "--jobs=many" }
    _, _ = parse(f[..], a6[..])
    _, e6, d6 := int_value(f[..], "jobs", 1)
    assert(e6 == InvalidValue && d6.arg == "many")
    a7 := [1]string.{ "--=x" }
    _, e7, _ := parse(f[..], a7[..])
    assert(e7 == UnknownFlag)
}

test "usage and show" (sys: *System) {
    f := table()
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    e1 := usage(&w, f[..])
    a := [1]string.{ "--jobs" }
    _, err, d := parse(f[..], a[..])
    e2 := show(&w, err, d)
    e3 := show(&w, InvalidValue, Detail.{ arg = "x", flag = "jobs" })
    e4 := show(&w, UnknownFlag, Detail.{ arg = "-z" })
    assert(e1 == ok && e2 == ok && e3 == ok && e4 == ok)
    want := "  -v, --verbose   more\n  -o, --out FILE  output\n  --jobs N        jobs\n  -q              quiet\n--jobs: missing value--jobs: invalid value 'x'-z: unknown flag"
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == want)
}
