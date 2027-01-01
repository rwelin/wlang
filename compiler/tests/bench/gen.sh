#!/bin/sh
# Generates a synthetic W source file of about $1 lines (default 1000000)
# on stdout.  The code mixes declarations, structs, enums, contracts,
# loops, switches, literals, comments and calls, roughly like real code.
lines=${1:-1000000}
awk -v lines="$lines" 'BEGIN {
    n = 0; i = 0
    print "io :: import \"std/io\""
    print "mem :: import \"std/mem\""
    print ""
    n = 3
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
        print "pub process" i " :: fn(items: []Item" i ", a: *Allocator, limit: int) -> (total: int, err: Error)"
        print "    requires limit > 0 && len(items) <= 1_000_000"
        print "    ensures total >= 0"
        print "{"
        print "    count := 0"
        print "    sum: f64 = 0.0"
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
        print "        else:"
        print "        }"
        print "    }"
        print "    buf: []u8"
        print "    buf, e := mem.make(a, 64)"
        print "    if e != ok { return _, e }"
        print "    defer mem.free_slice(a, buf)"
        print "    p := Item" i ".{ id = count, name = \"item\\n\", values = .{} }"
        print "    assert(count >= 0, \"count % must be non-negative\", count)"
        print "    return count + len(p.name), ok"
        print "}"
        print ""
        n += 38
        i++
    }
}'
