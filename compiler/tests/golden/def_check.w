// --def-check=report: the definition check of every generic, as one report
// line per error, with the pending sets; the exit status is that of the
// ordinary check (0 here). docs/plans/ct-functions.md, milestone M2a.
ast :: import "std/ast"

// an error that no binding of T removes (both pending sets are empty)
latent :: fn(x: $T) -> int {
    y: int = "one"
    return y
}

// an error in an expression pending on T
pending :: fn($T: type) -> int {
    K :: size_of(T)
    return K + "one"
}

// pending code that is never evaluated, and unknown types that absorb
quiet :: fn($N: int, xs: []$T) -> [N]T {
    a: [N]T
    b := a[N + 3]
    _ = xs[0].name + b
    return a
}

// no reports below: an unknown expected type binds a result pattern ...
zero_of :: fn() -> $U {
    u: U
    return u
}
expect :: fn($T: type) -> T {
    x: T = zero_of()
    return x
}
// ... a pending type name is a type ...
conv :: fn(x: $T) -> T { return cast(T, 0) }
// ... an unknown binding has an unknown type ...
wrap :: fn($D: type, f: fn(d: D) -> int) -> int { return 0 }
rewrap :: fn($D: type, f: fn(d: D) -> int) -> int { return wrap(D, f) }
// ... a variant query of a pending value is pending, and the bindings of
// an if or a union switch on a pending operand are pending constants (D8)
fields :: fn($T: type) -> int {
    if n := type_info(T).record {
        a: [n]u8
        return len(a)
    }
    return 0
}
U :: union { a: int; b: bool }
payload :: fn($u: U) -> int {
    switch u {
    case .a(n):
        a: [n]int
        return len(a)
    case .b(x): return 0
    }
}

// the rule adjustment of M2a: the end of a body is reachable only under a
// pending selection (valid for K true, or e .x): no E0513
E :: enum { x; y }
ends_if :: fn($K: bool) -> int {
    if K { return 1 }
}
ends_after :: fn($K: bool) -> int {
    if K { return 1 }
    x := 2
}
ends_switch :: fn($e: E) -> int {
    switch e {
    case .x: return 1
    case .y:
    }
}
ends_loop :: fn($K: bool) -> int {
    while true {
        if K { break }
    }
}
// ... through an else-if chain (K false, J true), in a pending switch
// clause, and for the block of an else clause (E0527) ...
a_elif :: fn($K: bool, $J: bool) -> int {
    if K { x := 1 } else if J { return 2 }
}
deep :: fn($e: E, $K: bool, $J: bool) -> int {
    switch e {
    case .x:
        if K { x := 1 } else if J { return 2 }
    case .y:
    }
}
leaves :: fn($K: bool, $J: bool, o: ?int) -> int {
    v := o else { if K { x := 1 } else if J { return 0 } }
    return v
}
// but an end that is reachable for every binding is reported, also when
// the pending selection is the else-if of a run-time one
b_stale :: fn($K: bool, rt: bool) -> int {
    if rt { x := 1 } else if K { return 2 }
}
ends_always :: fn($K: bool) -> int {
    for i in 0..3 {
        if K { return i }
    }
}

// code of the check that an evaluation would have to run is pending: a
// macro argument, a local function, a function literal
m :: fn(n: int) -> code { return ast.int_lit(cast(u64, n)) }
first_name :: fn($t: type) -> string { return field_info(t, 0).name }
by_macro :: fn($T: type, deep: bool) -> int {
    if deep { return @m(len(first_name(T))) }
    return 0
}
by_local :: fn($T: type) -> int {
    inner :: fn() -> int { return size_of(T) }
    x: [inner()]int
    return len(x)
}
by_literal :: fn($T: type) -> int {
    x: [#run (fn(i: int) -> int { return size_of(T) + i })(1)]int
    return len(x)
}

main :: fn(sys: *System) -> int { return 0 }
