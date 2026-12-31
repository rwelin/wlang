fmt  :: import "std/fmt"
meta :: import "std/meta"

Packet :: struct {
    kind:   u8
    length: u32
    flags:  u8
    stamp:  u64
}

// A function with a `type` parameter that is not $ runs only at compile
// time, so it may keep types in variables and loop over a type's fields.
padding :: fn(t: type) -> int {
    used := 0
    for i in 0..unwrap(type_info(t).record) {
        used += size_of(field_info(t, i).type)
    }
    return size_of(t) - used
}

largest_field :: fn(t: type) -> string {
    name, size := "", 0
    for i in 0..unwrap(type_info(t).record) {
        f := field_info(t, i)
        if size_of(f.type) > size {
            name, size = f.name, size_of(f.type)
        }
    }
    return name
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    _ = fmt.print(out, "% bytes, % of them padding\n", size_of(Packet), #run padding(Packet))
    _ = fmt.print(out, "the largest field is %\n", #run largest_field(Packet))
    _ = fmt.print(out, "stamp is at offset %\n", #run meta.offset_of(Packet, "stamp"))
    f :: field_info(Packet, 1)
    _ = fmt.print(out, "field 1: % % at offset %\n", f.name, type_name(f.type), f.offset)
    return 0
}
