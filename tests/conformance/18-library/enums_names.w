// rules: std.macro.enums macro.phase.module
// kind: run
fmt :: import "std/fmt"
enums :: import "std/enums"
Level :: enum u8 { low = 1; mid = 5; high = 9 }
@enums.to_string(Level, level_name)
@enums.from_string(Level, level_of)
main :: fn(sys: *System) -> int {
    for l in [3]Level.{ .low, .mid, .high } { _ = fmt.print(sys.stdout, "% ", level_name(l)) }
    if l := level_of("high") { _ = fmt.print(sys.stdout, "%", cast(u8, l)) }
    _ = fmt.print(sys.stdout, " %\n", level_of("none") == none)
    return 0
}
