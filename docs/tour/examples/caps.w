fmt  :: import "std/fmt"
io   :: import "std/io"
proc :: import "std/proc"

// This function can write to w and nothing else: no files, no heap, no clock.
greet :: fn(w: *io.Writer, name: string) -> Error {
    return fmt.print(w, "hello, %!\n", name)
}

main :: fn(sys: *System) -> int {
    name := "stranger"
    if len(sys.args) > 1 {
        name = sys.args[1]
    }
    if greet(sys.stdout, name) != ok { return 1 }
    if shell := proc.env(sys.process, "SHELL") {
        _ = fmt.print(sys.stdout, "SHELL is %\n", shell)
    }
    return 0
}
