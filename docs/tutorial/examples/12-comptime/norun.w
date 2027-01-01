fmt :: import "std/fmt"

Packet :: struct {
    kind:   u8
    length: u32
}

field_count :: fn(t: type) -> int {
    return unwrap(type_info(t).record)
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% fields\n", field_count(Packet))
    return 0
}
