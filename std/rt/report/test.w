// test.w: the output of the test runner (spec §19):
//
//   NAME ... ok|FAIL
//   [the trap report or the leak report of a failed test]
//   [--- output / what a failed test wrote / ---]
//   P passed, F failed

// "NAME ... " (before the test runs).
pub test_start :: fn(w: *Writer, name: string) {
    put(w, name)
    put(w, " ... ")
}

pub test_result :: fn(w: *Writer, pass: bool) {
    if pass { put(w, "ok\n") } else { put(w, "FAIL\n") }
}

// The output a failed test wrote (nothing when there is none).
pub test_output :: fn(w: *Writer, out: []u8) {
    if len(out) == 0 { return }
    put(w, "--- output\n")
    put_bytes(w, out)
    if out[len(out) - 1] != '\n' { put(w, "\n") }
    put(w, "---\n")
}

pub test_totals :: fn(w: *Writer, passed: int, failed: int) {
    put_int(w, passed)
    put(w, " passed, ")
    put_int(w, failed)
    put(w, " failed\n")
}

// The first line of a leak report: n > 0 allocations of the test were not freed.
pub leaks :: fn(w: *Writer, n: int) {
    put(w, "leak: ")
    put_int(w, n)
    if n == 1 { put(w, " allocation was not freed\n") } else { put(w, " allocations were not freed\n") }
}

// One leaked allocation of size bytes, allocated at loc in func ("": unknown).
pub leak :: fn(w: *Writer, size: u64, loc: string, func: string) {
    put(w, "  ")
    put_uint(w, size)
    put(w, " bytes allocated at ")
    if len(loc) == 0 {
        put(w, "?")
    } else {
        put(w, loc)
        put(w, " in ")
        put(w, func)
    }
    put(w, "\n")
}

test "test runner output" {
    f: Fixed
    w := fixed_writer(&f)
    test_start(&w, "t")
    test_result(&w, false)
    leaks(&w, 1)
    leak(&w, 8, "a.w:2:3", "f")
    leak(&w, 16, "", "")
    out: [1]u8
    out[0] = 'x'
    test_output(&w, out[..])
    test_output(&w, out[..0])
    test_totals(&w, 2, 1)
    expect(&f, "t ... FAIL\nleak: 1 allocation was not freed\n  8 bytes allocated at a.w:2:3 in f\n  16 bytes allocated at ?\n--- output\nx\n---\n2 passed, 1 failed\n")
}
