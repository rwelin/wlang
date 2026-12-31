// The examples of std/proc, shown in its reference (std/STYLE.md §11).
proc :: import "std/proc"
fs :: import "std/fs"
mem :: import "std/mem"

test "example: proc.env" (sys: *System) {
    shell := "sh"
    if s := proc.env(sys.process, "SHELL") { shell = s }
    assert(len(shell) > 0)
}

test "example: proc.run" (sys: *System) {
    args := [1]string.{ "hello" }
    out, err, d := proc.run(sys.process, sys.fs, sys.alloc, proc.Command.{ path = "echo", args = args[..] }, 1 << 20)
    if err != ok {
        _ = proc.show(sys.stderr, err, d)       // e.g. "spawn echo: not found"
        return
    }
    defer mem.free_slice(sys.alloc, out.stdout)
    assert(proc.success(out.status) && len(out.stdout) == 6)
}

test "example: proc.spawn" (sys: *System) {
    // a child with a pipe to its input; its output goes where ours goes
    c, err := proc.spawn(sys.process, proc.Command.{ path = "/bin/cat", stdin = .pipe, stdout = .null })
    if err != ok { return }
    msg := [3]u8.{ 'h', 'i', '\n' }
    _ = fs.write(sys.fs, c.stdin, msg[..])
    _ = fs.close(sys.fs, c.stdin)
    st, err2 := proc.wait(sys.process, c)
    assert(err2 == ok && st.code == 0 && st.signal == 0)
}
