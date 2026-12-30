// rules: ct.typeinfo ct.typeinfo.def ct.typeinfo.known code.type.def
// kind: run
// The variants without parts, integer and float types (int and uint are
// i64 and u64).
fmt :: import "std/fmt"
name :: fn(t: type) -> string {
    switch type_info(t) {
    case .boolean: return "boolean"
    case .rune: return "rune"
    case .string: return "string"
    case .error_value: return "error_value"
    case .any_value: return "any_value"
    case .raw_pointer: return "raw_pointer"
    case .type_value: return "type_value"
    case .bytes_value: return "bytes_value"
    case .code_value: return "code_value"
    case .integer(i):
        if i.signed { return "signed" }
        return "unsigned"
    case .float(bits):
        if bits == 32 { return "float32" }
        return "float64"
    else: return "other"
    }
}
bits :: fn(t: type) -> int { return unwrap(type_info(t).integer).bits }
NAMES :: [_]string.{ name(bool), name(rune), name(string), name(Error), name(any), name(rawptr), name(type),
    name(bytes), name(code), name(i8), name(u32), name(f32), name(f64), name(*int) }
BITS :: [_]int.{ bits(i8), bits(u16), bits(i32), bits(u64), bits(int), bits(uint) }
main :: fn(sys: *System) -> int {
    for s in NAMES { _ = fmt.print(sys.stdout, "% ", s) }
    _ = fmt.print(sys.stdout, "\n")
    for b in BITS { _ = fmt.print(sys.stdout, "% ", b) }
    _ = fmt.print(sys.stdout, "\n% %\n", unwrap(type_info(int).integer).signed, unwrap(type_info(uint).integer).signed)
    return 0
}
