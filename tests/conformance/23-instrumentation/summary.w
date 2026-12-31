// rules: instr.out.summary instr.zone.tree instr.flag.instrument instr.prof.zone instr.prof.count instr.prim.record
// kind: instr
// example: 22_11.w
fmt :: import "std/fmt"
prof :: import "std/prof"

pub checksum :: fn(data: []u8) -> u64 {
    h: u64 = 0
    @prof.zone("checksum") {
        for b in data {
            h = (h ^ cast(u64, b)) *% 0x100000001b3
        }
        @prof.count("checksum.bytes", len(data))
    }
    return h
}

main :: fn(sys: *System) -> int {
    bytes := [_]u8.{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }
    total: u64 = 0
    for i in 0..1000 {
        @prof.zone("round") {
            total +%= checksum(bytes[..])
        }
    }
    _ = fmt.print(sys.stdout, "%\n", total)
    return 0
}
