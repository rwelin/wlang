// rules: syn.type_ctx.reset syn.fn.literal_or_type
// kind: run
// a result type in parentheses is not in type context, so "(fn() -> int
// { ... })" is a literal; here it is used as an array length expression
// argument through a call: the length is computed at compile time
fmt :: import "std/fmt"
seven :: fn() -> int { return 7 }
main :: fn(sys: *System) -> int {
    a : [(fn() -> int { return 3 })()]int
    b : [seven()]u8
    _ = fmt.print(sys.stdout, "% %\n", len(a), len(b))
    return 0
}
