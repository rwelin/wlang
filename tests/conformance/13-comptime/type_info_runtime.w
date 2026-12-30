// rules: ct.typeinfo.runtime type.type.no_runtime
// kind: compile-error
// flags: --lib
// TypeInfo, FieldInfo and the types read from them are compile-time-only:
// only the integers and strings read from them reach run time.
S :: struct { a: int }
f :: fn() -> int {
    t := type_info(S)
    g := field_info(S, 0)
    return 0
}
h :: fn() -> int {
    switch type_info(S) {
    case .record(n): return n
    else: return 0
    }
}
k :: fn() -> string { return field_info(S, 0).name }
