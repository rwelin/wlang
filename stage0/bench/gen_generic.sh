#!/bin/sh
# Generates a W program with many generic instantiations (default 2000
# types, each instantiating several generic functions and type functions,
# plus value-parameter instantiations and compile-time constants), for the
# heavy-generic checker benchmark.
types=${1:-2000}
awk -v types="$types" 'BEGIN {
    print "Box :: fn($T: type) -> type { return struct { pub item: T; pub count: int } }"
    print "Arr :: fn($N: int) -> type { return struct { pub v: [N]int } }"
    print "wrap :: fn(x: $T) -> Box(T) { return Box(T).{ item = x, count = 1 } }"
    print "get :: fn(b: *Box($T)) -> T requires b.count > 0 { return b.item }"
    print "swap :: fn(a: *$T, b: *T) { t := a.*; a.* = b.*; b.* = t }"
    print "first :: fn(xs: []$T, d: T) -> T {"
    print "    if len(xs) == 0 { return d }"
    print "    return xs[0]"
    print "}"
    print "sum :: fn(a: *Arr($N)) -> int {"
    print "    s := 0"
    print "    for i in 0..N { s += a.v[i] }"
    print "    return s"
    print "}"
    print "tri :: fn(n: int) -> int { s := 0; for i in 0..n + 1 { s += i }; return s }"
    for (i = 0; i < types; i++) {
        print "S" i " :: struct { a: int; b: [" (i % 7 + 1) "]u8 }"
        print "use" i " :: fn() -> int {"
        print "    x := S" i ".{ a = " i " }"
        print "    y := S" i ".{ a = " i + 1 " }"
        print "    swap(&x, &y)"
        print "    b := wrap(x)"
        print "    c := wrap(&b)"
        print "    arr := [_]S" i ".{ x, y }"
        print "    z := first(arr[..], y)"
        print "    v := Arr(" (i % 500 + 1) ").{}"
        print "    K :: tri(" (i % 300) ")"
        print "    return get(&b).a + get(&c).item.a + z.a + sum(&v) + K"
        print "}"
    }
    print "main :: fn(sys: *System) -> int {"
    print "    t := 0"
    for (i = 0; i < types; i += 97) print "    t += use" i "()"
    print "    return t % 256"
    print "}"
}'
