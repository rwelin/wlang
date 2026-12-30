// std/enums: functions over an enum type, declared at module scope by
// macros (spec §18.13).
//
// `@enums.to_string(Color, color_name)` declares
// `color_name :: fn(v: Color) -> string`; the generated code is an
// exhaustive `switch` a user could write by hand.
//
// Errors: `NotAnEnum` (a failure at the invocation).
ast :: import "std/ast"

// The type argument of a macro is not an enum type.
pub NotAnEnum :: error "the type is not an enum type"

// Declares `name :: fn(v: E) -> string`, which returns the name of v's
// member.
//
// Errors: `NotAnEnum` if E is not an enum type.
pub to_string :: fn($E: type, name: code) -> (code, Error(ast.Failure)) {
    ei := type_info(E).enumeration
    if ei == none { return ast.absent(), NotAnEnum, ast.Failure.{ note = type_name(E) } }
    cases := ast.list()
    for i in 0..unwrap(ei).members {
        m := member_info(E, i).name
        cases = ast.concat(cases, #quote { case .$(m): return $(m) })
    }
    return #quote {
        $(name) :: fn(v: $(E)) -> string {
            switch v { $(..cases) }
        }
    }, ok
}

// Declares `name :: fn(s: string) -> ?E`, which returns the member named
// s, or none.
//
// Errors: `NotAnEnum` if E is not an enum type.
pub from_string :: fn($E: type, name: code) -> (code, Error(ast.Failure)) {
    ei := type_info(E).enumeration
    if ei == none { return ast.absent(), NotAnEnum, ast.Failure.{ note = type_name(E) } }
    tests := ast.list()
    for i in 0..unwrap(ei).members {
        m := member_info(E, i).name
        tests = ast.concat(tests, #quote { if s == $(m) { return $(E).$(m) } })
    }
    return #quote {
        $(name) :: fn(s: string) -> ?$(E) {
            $(..tests)
            return none
        }
    }, ok
}
