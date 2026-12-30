// rules: ct.typeinfo.def ct.typeinfo.runtime
// kind: run
// field_info, member_info and variant_info, in declaration order; the
// names and integers read from them are materialisable.
fmt :: import "std/fmt"
S :: struct { a: u8; pub b: int; c: [3]i16 }
E :: enum i8 { lo = -2; mid; hi = 100 }
W :: enum u64 { big = 0xFFFF_FFFF_FFFF_FFFF }
U :: union { n: int; none_; p: *S }
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % %\n", field_info(S, 0).name, type_name(field_info(S, 0).type), field_info(S, 0).offset, field_info(S, 0).is_pub)
    _ = fmt.print(sys.stdout, "% % % %\n", field_info(S, 1).name, type_name(field_info(S, 1).type), field_info(S, 1).offset, field_info(S, 1).is_pub)
    _ = fmt.print(sys.stdout, "% % % %\n", field_info(S, 2).name, type_name(field_info(S, 2).type), field_info(S, 2).offset, field_info(S, 2).is_pub)
    _ = fmt.print(sys.stdout, "% % %\n", member_info(E, 0).name, bitcast(i64, member_info(E, 0).pattern), member_info(E, 1).pattern)
    _ = fmt.print(sys.stdout, "% % %\n", member_info(E, 2).name, member_info(E, 2).pattern, member_info(W, 0).pattern)
    m :: member_info(E, 1)      // MemberInfo is not compile-time-only
    x := m
    _ = fmt.print(sys.stdout, "% %\n", x.name, x.pattern)
    _ = fmt.print(sys.stdout, "% % %\n", variant_info(U, 0).name, variant_info(U, 0).has_payload, type_name(variant_info(U, 0).payload))
    _ = fmt.print(sys.stdout, "% % %\n", variant_info(U, 1).name, variant_info(U, 1).has_payload, type_name(variant_info(U, 1).payload))
    _ = fmt.print(sys.stdout, "%\n", type_name(variant_info(U, 2).payload))
    return 0
}
