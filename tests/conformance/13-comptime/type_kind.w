// rules: ct.typekind.def ct.introspect.v0
// kind: run
fmt :: import "std/fmt"
E :: enum { a }
U :: union { a: int }
S :: struct {}
D :: distinct int
Bad :: error "bad"
name :: fn(k: TypeKind) -> string {
    switch k {
    case .boolean: return "boolean"
    case .integer: return "integer"
    case .float: return "float"
    case .rune: return "rune"
    case .string: return "string"
    case .array: return "array"
    case .slice: return "slice"
    case .pointer: return "pointer"
    case .optional: return "optional"
    case .record: return "record"
    case .enumeration: return "enumeration"
    case .tagged: return "tagged"
    case .function: return "function"
    case .error_value: return "error_value"
    case .any_value: return "any_value"
    case .raw_pointer: return "raw_pointer"
    case .type_value: return "type_value"
    else: return "bytes_value"     // w1 only (type.bytes.form)
    }
}
main :: fn(sys: *System) -> int {
    ks := [_]TypeKind.{ type_kind(bool), type_kind(u8), type_kind(f32), type_kind(rune), type_kind(string),
        type_kind([2]int), type_kind([]int), type_kind(*int), type_kind(?int), type_kind(S), type_kind(E),
        type_kind(U), type_kind(fn()), type_kind(Error), type_kind(any), type_kind(rawptr), type_kind(type),
        type_kind(D) }
    for k in ks { _ = fmt.print(sys.stdout, "% ", name(k)) }
    _ = fmt.print(sys.stdout, "\n% %\n", cast(int, TypeKind.boolean), cast(int, TypeKind.type_value))
    return 0
}
