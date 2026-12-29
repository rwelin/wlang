// rules: fn.name.display type.name.ct_value
// kind: trap
// the display name of a generic instantiation formats its compile-time
// arguments like canonical type names
S :: struct { a: int; b: string }
g :: fn($c: rune, $s: S) {
    panic("stop")
}
main :: fn(sys: *System) -> int {
    g('\t', .{a = 1, b = "q"})
    return 0
}
