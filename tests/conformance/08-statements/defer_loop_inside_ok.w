// rules: stmt.defer.no_return stmt.break.defer
// kind: run
// break/continue that stay inside the defer body are fine
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    {
        defer {
            for i in 0..5 {
                if i == 1 { continue }
                if i == 3 { break }
                _ = fmt.print(sys.stdout, "%", i)
            }
            _ = fmt.print(sys.stdout, "\n")
        }
    }
    return 0
}
