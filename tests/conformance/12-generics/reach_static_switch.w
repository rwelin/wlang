// rules: stmt.switch.static generic.body.reach stmt.reach.static
// kind: run
// A switch on a comptime-known operand selects one clause; in an
// instantiation the others are not checked. (Their code depends on the
// operand, so the definition check accepts it, generic.def.pending; it is
// invalid only for the bindings of these instantiations.)
U :: union { a: int; b: bool }
K :: U.a(3)
E :: enum { x; y; z }
pick :: fn($e: E) -> int {
    switch e {
    case .x: return 1
    case .y:
        a: [cast(int, e) - 1]int        // [-1]int for .x
        return len(a)
    else: return 3
    }
}
pay :: fn($u: U) -> int {
    switch u {
    case .a(n):
        a: [n]int
        return len(a)
    case .b(x):
        a: [len(type_name(type_of(unwrap(u.b))))]int    // unwrap traps for .a
        return 0
    }
}
opt :: fn($o: ?int) -> int {
    if v := o {
        a: [v]int
        return len(a)
    }
    return 0
}
main :: fn(sys: *System) -> int {
    s := 0
    switch K {
    case .a(n): s += n
    case .b(x): s += 100
    }
    return pick(.x) + pick(.z) + pay(K) + opt(2) + opt(none) + s - 12
}
