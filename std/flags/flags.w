// std/flags: bit sets over an enum type, declared at module scope by a
// macro (spec §18.13).
//
// `@flags.derive(Perm, Perms, perm_bit)` declares `Perms :: distinct u8`
// (the smallest unsigned type with one bit per member of `Perm`) and
// `perm_bit :: fn(e: Perm) -> Perms`; sets are combined with `|`, `&`
// and `~` on the underlying integer type (`cast`).
//
// Errors: `NotAnEnum`, `TooManyMembers` (failures at the invocation).
ast :: import "std/ast"

// The type argument is not an enum type.
pub NotAnEnum :: error "the type is not an enum type"

// The enum has more than 64 members.
pub TooManyMembers :: error "the enum has more than 64 members"

// Declares `set :: distinct uN`, the smallest of `u8`, `u16`, `u32` and
// `u64` with a bit per member of E, and `bit :: fn(e: E) -> set`, which
// maps the k-th member (in declaration order, from 0) to the set with
// only bit k.
//
// Errors: `NotAnEnum` if E is not an enum type, `TooManyMembers` if it
// has more than 64 members.
pub derive :: fn($E: type, set: code, bit: code) -> (code, Error(ast.Failure)) {
    ei := type_info(E).enumeration
    if ei == none { return ast.absent(), NotAnEnum, ast.Failure.{ note = type_name(E) } }
    n := unwrap(ei).members
    if n > 64 { return ast.absent(), TooManyMembers, ast.Failure.{ note = type_name(E) } }
    u := u64
    if n <= 8 { u = u8 } else if n <= 16 { u = u16 } else if n <= 32 { u = u32 }
    cases := ast.list()
    for i in 0..n {
        m := member_info(E, i).name
        v := ast.int_lit(cast(u64, 1) << cast(u64, i))
        cases = ast.concat(cases, #quote { case .$(m): return cast($(set), cast($(u), $(v))) })
    }
    return #quote {
        $(set) :: distinct $(u)
        $(bit) :: fn(e: $(E)) -> $(set) {
            switch e { $(..cases) }
        }
    }, ok
}
