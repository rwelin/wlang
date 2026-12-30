fmt :: import "std/fmt"
meta :: import "std/meta"

Header :: struct { magic: u32; version: u16; flags: u8; size: u64 }

// A `type` parameter that is not `$` makes this a compile-time-only function:
// it runs only at compile time, so it may loop over a type's fields.
padding :: fn(t: type) -> int {
    used := 0
    for i in 0..unwrap(type_info(t).record) { used += size_of(field_info(t, i).type) }
    return size_of(t) - used
}

main :: fn(sys: *System) -> int {
    f :: field_info(Header, 3)
    _ = fmt.print(sys.stdout, "% is a % at offset %\n", f.name, type_name(f.type), f.offset)
    _ = fmt.print(sys.stdout, "padding: % bytes, version at %\n", #run padding(Header), #run meta.offset_of(Header, "version"))
    _ = fmt.print(sys.stdout, "C-compatible: %\n", #run meta.is_c_compatible(Header))
    return 0
}
