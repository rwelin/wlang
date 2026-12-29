// rules: syn.type_ctx.reset syn.type_ctx.where
// kind: run
// The member value of an enum in a parameter type is an ordinary expression:
// the type-context flag is reset, so `fn() -> u32 { … }` is a function literal.
fmt :: import "std/fmt"
f :: fn(e: enum { a = #run fn() -> u32 { return 7 }() }) -> u32 { return cast(u32, e) }
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", f(.a))
    return 0
}
