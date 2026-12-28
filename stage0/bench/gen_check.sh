#!/bin/sh
# Generates a large *well-typed* W program of about $1 lines (default
# 1000000) on stdout, for the lex+parse+check benchmark.  Like gen.sh, but
# every construct is accepted by `w check`: no generic calls, every Error
# is checked, and contracts call only pure functions.
lines=${1:-1000000}
awk -v lines="$lines" 'BEGIN {
    print "io :: import \"std/io\""
    print "mem :: import \"std/mem\""
    print ""
    print "make_buf :: fn(a: *Allocator, n: int) -> ([]u8, Error) requires n >= 0 { panic(\"benchmark stub\") }"
    print "free_buf :: fn(a: *Allocator, b: []u8) { panic(\"benchmark stub\") }"
    print "in_range :: fn(x: int, lo: int, hi: int) -> bool { return x >= lo && x < hi }"
    print ""
    n = 7; i = 0
    while (n < lines) {
        print "// Item" i " holds a few fields."
        print "pub Item" i " :: struct {"
        print "    pub id: int"
        print "    name: string"
        print "    values: []f64"
        print "    next: ?*Item" i
        print "}"
        print ""
        print "Kind" i " :: enum u8 { alpha; beta = 2; gamma }"
        print ""
        print "valid" i " :: fn(items: []Item" i ", limit: int) -> bool {"
        print "    for item in items {"
        print "        if !in_range(item.id, 0, limit) { return false }"
        print "    }"
        print "    return true"
        print "}"
        print ""
        print "pub process" i " :: fn(items: []Item" i ", a: *Allocator, limit: int) -> (total: int, err: Error)"
        print "    requires limit > 0 && len(items) <= 1_000_000"
        print "    requires valid" i "(items, limit)"
        print "    ensures total >= 0"
        print "{"
        print "    count := 0"
        print "    sum : f64 = 0.0"
        print "    for item, k in items {"
        print "        if item.id < 0 || item.id >= limit {"
        print "            return _, mem.OutOfMemory"
        print "        } else if item.id % 2 == 0 {"
        print "            count += 1"
        print "        }"
        print "        for v in item.values { sum += v * 2.5e-3 }"
        print "        switch cast(Kind" i ", k & 3) {"
        print "        case .alpha: count += 0x1F"
        print "        case .beta, .gamma:"
        print "            count = (count << 1) ^ 0b1010"
        print "        }"
        print "    }"
        print "    buf, e := make_buf(a, 64)"
        print "    if e != ok { return _, e }"
        print "    defer free_buf(a, buf)"
        print "    p := Item" i ".{ id = count, name = \"item\\n\", values = .{} }"
        print "    assert(count >= 0, \"count % must be non-negative\", count)"
        if (i > 0) {
            print "    sub, e2 := process" (i - 1) "(.{}, a, limit)"
            print "    if e2 != ok { return _, e2 }"
            print "    count += sub"
            n += 3
        }
        print "    return count + len(p.name), ok"
        print "}"
        print ""
        n += 46
        i++
    }
}'
