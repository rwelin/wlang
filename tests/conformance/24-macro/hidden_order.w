// rules: macro.hyg.hidden type.name.canonical macro.phase.lookup
// kind: run
// K is the number of the module-scope invocation in location order, so it
// does not depend on the order of expansion: @named(Later, a) waits for
// @later, written after it, but is K 1.  An invocation spliced by
// expansion K is K.J.
fmt :: import "std/fmt"
named :: fn($T: type, get: code) -> code {
    return #quote {
        Hid :: struct { t: $(T) }
        $(get) :: fn() -> string { return type_name(Hid) }
    }
}
later :: fn(name: code) -> code {
    return #quote {
        Mark :: struct {}
        $(name) :: struct { m: Mark }
    }
}
twice :: fn(x: code, y: code) -> code {
    return #quote {
        @named(int, $(x))
        @named(bool, $(y))
    }
}
@named(Later, a)
@later(Later)
@twice(b, c)
@named(int, d)
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % %\n", a(), b(), c(), d())
    _ = fmt.print(sys.stdout, "%\n", type_name(Later))
    return 0
}
