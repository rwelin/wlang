// rules: type.size.max
// kind: compile-error
// flags: --lib
Big :: [0x3FFF_FFFF_FFFF_FFFF]u8
Huge :: [0x4000_0000_0000_0000]u8
