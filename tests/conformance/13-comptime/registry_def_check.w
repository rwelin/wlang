// rules: ct.registry.def generic.def.check generic.def.pending
// kind: run
// The keys of a registry include those of the definition checks: "other",
// in code that id(int) does not reach, and "never", in a generic that
// nothing instantiates. A pending key is not one: only the instantiation
// id(int) gives "i64".
fmt :: import "std/fmt"
R :: struct {}
id :: fn($T: type) -> StaticId {
    if size_of(T) == 8 { return static_id(R, type_name(T)) }
    return static_id(R, "other")
}
never :: fn($T: type) -> StaticId { return static_id(R, "never") }
main :: fn(sys: *System) -> int {
    _ = id(int)
    for i in 0..static_count(R) { _ = fmt.print(sys.stdout, "%\n", static_key(static_at(R, i))) }
    return 0
}
