fmt :: import "std/fmt"

// Two mistakes: the quote adds a string to a number, and it uses
// sys, which is not a name where the macro is defined.
report :: fn(e: code) -> code {
    return #quote(fmt.print(sys.stdout, "%\n", "result: " + $(e)))
}

first :: fn(sys: *System) {
    _ = @report(6 * 7)
}

main :: fn(sys: *System) -> int {
    first(sys)
    return 0
}
