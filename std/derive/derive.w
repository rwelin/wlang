// std/derive: equality and hashing of a type, declared at module scope
// by macros (spec §18.13).
//
// `@derive.eq(Point, point_eq)` declares `point_eq :: fn(a: Point, b:
// Point) -> bool`, which compares field by field; `@derive.hash(Point,
// point_hash)` declares a seeded hash function that agrees with it, so
// that `map.KeyOps(Point).{ hash = point_hash, eq = point_eq }` makes
// Point a map key. Fields of
// struct, array and optional types are compared and hashed element by
// element, the others with `==` and the hashes of `std/map`.
//
// Errors: `Unsupported` (a failure at the invocation: a part of the type
// has no equality or no hash).
ast :: import "std/ast"
map :: import "std/map"

// A part of the type has no equality (a slice, a union, a function,
// `any`) or, for `hash`, no hash (also floats).
pub Unsupported :: error "the type has a part without equality or hash"

// Declares the pure `name :: fn(a: T, b: T) -> bool`, true iff a and b
// are equal field by field, in declaration order.
//
// Errors: `Unsupported` if a part of T has no equality.
pub eq :: fn($T: type, name: code) -> (code, Error(ast.Failure)) {
    a := ast.fresh("a")
    b := ast.fresh("b")
    body, why := compare(T, a, b)
    if why != "" { return ast.absent(), Unsupported, ast.Failure.{ note = why } }
    return #quote {
        $(name) :: fn($(a): $(T), $(b): $(T)) -> bool {
            $(..body)
            return true
        }
    }, ok
}

// Declares the pure `name :: fn(seed: u64, v: T) -> u64` (the shape of
// `map.KeyOps(T).hash`), which starts from the FNV offset basis ^ seed and
// combines the hashes of the fields in declaration order (strings with
// `map.hash_string`; integers, enums, runes and `bool` with
// `map.hash_int`, each under seed 0), so that values equal by `eq` have
// equal hashes under every seed.
//
// Errors: `Unsupported` if a part of T has no hash.
pub hash :: fn($T: type, name: code) -> (code, Error(ast.Failure)) {
    seed := ast.fresh("seed")
    v := ast.fresh("v")
    h := ast.fresh("h")
    body, why := mix(T, v, h)
    if why != "" { return ast.absent(), Unsupported, ast.Failure.{ note = why } }
    return #quote {
        $(name) :: fn($(seed): u64, $(v): $(T)) -> u64 {
            $(h): u64 = 14695981039346656037 ^ $(seed)
            $(..body)
            return $(h)
        }
    }, ok
}

// Combines h with x (the step of `hash`): `(h ^ x) *% 1099511628211`.
//
// Pure.
pub combine :: fn(h: u64, x: u64) -> u64 {
    return (h ^ x) *% 1099511628211
}

// Statements that return false unless x == y (both of type t), or the
// name of a type without equality.
compare :: fn(t: type, x: code, y: code) -> (code, string) {
    switch type_info(t) {
    case .record(n):
        out := ast.list()
        for i in 0..n {
            f := field_info(t, i)
            s, why := compare(f.type, #quote($(x).$(f.name)), #quote($(y).$(f.name)))
            if why != "" { return out, why }
            out = ast.concat(out, s)
        }
        return out, ""
    case .array(ai):
        i := ast.fresh("i")
        s, why := compare(ai.elem, #quote($(x)[$(i)]), #quote($(y)[$(i)]))
        return #quote { for $(i) in 0..$(ast.int_lit(cast(u64, ai.len))) { $(..s) } }, why
    case .optional(e):
        p := ast.fresh("p")
        q := ast.fresh("q")
        s, why := compare(e, p, q)
        return #quote {
            if ($(x) == none) != ($(y) == none) { return false }
            if $(p) := $(x) {
                if $(q) := $(y) { $(..s) }
            }
        }, why
    case .boolean, .rune, .string, .error_value, .raw_pointer, .integer, .float, .pointer, .enumeration:
        return #quote { if $(x) != $(y) { return false } }, ""
    case .distinct_type(b):
        return compare(b, #quote(cast($(b), $(x))), #quote(cast($(b), $(y))))
    else:
        return ast.list(), type_name(t)
    }
}

// Statements that combine h with the hash of x (of type t), or the name
// of a type without a hash.
mix :: fn(t: type, x: code, h: code) -> (code, string) {
    switch type_info(t) {
    case .record(n):
        out := ast.list()
        for i in 0..n {
            f := field_info(t, i)
            s, why := mix(f.type, #quote($(x).$(f.name)), h)
            if why != "" { return out, why }
            out = ast.concat(out, s)
        }
        return out, ""
    case .array(ai):
        i := ast.fresh("i")
        s, why := mix(ai.elem, #quote($(x)[$(i)]), h)
        return #quote { for $(i) in 0..$(ast.int_lit(cast(u64, ai.len))) { $(..s) } }, why
    case .optional(e):
        p := ast.fresh("p")
        s, why := mix(e, p, h)
        return #quote {
            if $(p) := $(x) {
                $(h) = combine($(h), 1)
                $(..s)
            } else {
                $(h) = combine($(h), 0)
            }
        }, why
    case .string:
        return #quote { $(h) = combine($(h), map.hash_string(0, $(x))) }, ""
    case .integer(ii):
        if !ii.signed && ii.bits == 64 { return #quote { $(h) = combine($(h), map.hash_u64(0, $(x))) }, "" }
        return #quote { $(h) = combine($(h), map.hash_int(0, cast(int, $(x)))) }, ""
    case .boolean, .rune, .enumeration:
        return #quote { $(h) = combine($(h), map.hash_int(0, cast(int, $(x)))) }, ""
    case .distinct_type(b):
        return mix(b, #quote(cast($(b), $(x))), h)
    else:
        return ast.list(), type_name(t)
    }
}
