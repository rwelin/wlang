// rules: mod.import.resolve conf.impl.accept
// kind: check
// flags: --lib
io :: import "std/io"
fs :: import "std/fs"
mem :: import "std/mem"
str :: import "std/str"
fmt :: import "std/fmt"
diag :: import "std/diag"
c :: import "std/c"
raw :: import "std/raw"
time :: import "std/time"
proc :: import "std/proc"
thread :: import "std/thread"
core :: import "std/core"
f :: fn(sys: *System) -> Error {
    err := fmt.print(sys.stdout, "% and %\n", 1, "two")
    if err != ok { return err }
    if fs.NotFound == core.NotFound && mem.OutOfMemory == core.OutOfMemory { }
    _ = str.compare("a", "b")
    _ = time.monotonic_ns(sys.clock)
    _ = proc.env(sys.process, "HOME")
    n : c.int = 3
    _ = n
    return io.write_str(sys.stderr, "x")
}
