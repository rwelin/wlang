fmt  :: import "std/fmt"
mem  :: import "std/mem"
proc :: import "std/proc"
str  :: import "std/str"

main :: fn(sys: *System) -> int {
    args := [1]string.{ "-s" }
    cmd := proc.Command.{ path = "uname", args = args[..] }
    out, err, d := proc.run(sys.process, sys.fs, sys.alloc, cmd, 4096)
    if err != ok {
        _ = proc.show(sys.stderr, err, d)
        return 1
    }
    defer mem.free_slice(sys.alloc, out.stdout)
    name := ""
    unsafe { name, _ = str.view_bytes(out.stdout) }
    _ = fmt.print(sys.stdout, "uname says % (exit %)\n", str.trim(name), out.status.code)
    return 0
}
