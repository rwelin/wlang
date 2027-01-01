fmt  :: import "std/fmt"
proc :: import "std/proc"

greeting :: fn(p: *proc.Process) -> string {
    if g := proc.env(p, "GREETING") {
        return g
    }
    return "hello"
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%, world\n", greeting(sys.process))
    return 0
}
