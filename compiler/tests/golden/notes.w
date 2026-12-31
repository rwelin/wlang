// Diagnostics in spliced code: where it was written, and the chain of
// invocations (human format only).
fmt :: import "std/fmt"

label :: fn(v: code) -> code { return #quote("n = " + $(v)) }
inner :: fn(v: code) -> code { return #quote($(v) + "s") }
outer :: fn(v: code) -> code { return #quote(1 + @inner($(v))) }
say :: fn(e: code) -> code { return #quote(fmt.print(sys.stdout, "%\n", $(e))) }

a :: fn() -> string { return @label(21) }
b :: fn() -> int { return @outer(5) }
c :: fn(sys: *System) { _ = @say(1) }

main :: fn(sys: *System) -> int { return 0 }
