// std/soa: the struct-of-arrays form of a struct type, declared at module
// scope by a macro (spec §18.13).
//
// `@soa.derive(Particle, Particles, particles_make, particles_free,
// particle_get, particle_set)` declares `Particles :: struct { pub len:
// int; pub x: []f64; … }` with one slice per field of `Particle`, and the
// functions that allocate, free, read and write it; the slices are
// allocated with `mem.make` and freed with `mem.free_slice`.
//
// Errors: `NotAStruct` (a failure at the invocation).
ast :: import "std/ast"
mem :: import "std/mem"

// The type argument is not a struct type, or it has a field whose type is
// not zeroable or a field named `len`.
pub NotAStruct :: error "the type is not a struct type with zeroable fields"

// Declares the struct-of-arrays type `s` of struct type T (a `pub len`
// and a `pub` slice per field of T, with the field's name) and
// `make :: fn(a: *Allocator, n: int) -> (s, Error)` (n zero elements),
// `free :: fn(a: *Allocator, v: s)`, `get :: fn(v: *s, i: int) -> T`
// and `set :: fn(v: *s, i: int, x: T)` (both `requires 0 <= i && i <
// v.len`).
//
// Errors: `NotAStruct` if T is not a struct type whose fields are
// zeroable and not named `len`.
pub derive :: fn($T: type, s: code, make: code, free: code, get: code, set: code) -> (code, Error(ast.Failure)) {
    n := type_info(T).record
    if n == none { return ast.absent(), NotAStruct, ast.Failure.{ note = type_name(T) } }
    fields := ast.list()
    allocs := ast.list()
    frees := ast.list()
    reads := ast.list()
    writes := ast.list()
    for i in 0..unwrap(n) {
        f := field_info(T, i)
        if !is_zeroable(f.type) || f.name == "len" { return ast.absent(), NotAStruct, ast.Failure.{ note = f.name } }
        if st := ast.node(#quote(struct { pub $(f.name): []$(f.type) })).struct_type { fields = ast.concat(fields, st) }
        allocs = ast.concat(allocs, #quote {
            v.$(f.name), err = mem.make($(f.type), a, n)
            if err != ok {
                $(free)(a, v)
                return _, err
            }
        })
        frees = ast.concat(frees, #quote { mem.free_slice(a, v.$(f.name)) })
        reads = ast.concat(reads, #quote { x.$(f.name) = v.$(f.name)[i] })
        writes = ast.concat(writes, #quote { v.$(f.name)[i] = x.$(f.name) })
    }
    // the error of the allocations (none for a struct without fields)
    err_decl := ast.list()
    if unwrap(n) > 0 { err_decl = #quote { err := ok } }
    return #quote {
        $(s) :: struct {
            pub len: int
            $(..fields)
        }
        $(make) :: fn(a: *Allocator, n: int) -> ($(s), Error)
            requires n >= 0
        {
            v := $(s).{ len = n }
            $(..err_decl)
            $(..allocs)
            return v, ok
        }
        $(free) :: fn(a: *Allocator, v: $(s)) {
            $(..frees)
        }
        $(get) :: fn(v: *$(s), i: int) -> $(T)
            requires 0 <= i && i < v.len
        {
            x: $(T)
            $(..reads)
            return x
        }
        $(set) :: fn(v: *$(s), i: int, x: $(T))
            requires 0 <= i && i < v.len
        {
            $(..writes)
        }
    }, ok
}
