// rules: core.proc.spawn core.proc.wait core.proc.detail std.proc.run std.proc.show
// kind: run
// child processes on a POSIX system: arguments, PATH, environment,
// directory, pipes, exit statuses and signals, errors
fmt :: import "std/fmt"
fs :: import "std/fs"
mem :: import "std/mem"
proc :: import "std/proc"
str :: import "std/str"
run :: fn(sys: *System, cmd: proc.Command, limit: int) {
    out, err, d := proc.run(sys.process, sys.alloc, cmd, limit)
    if err != ok {
        _ = proc.show(sys.stdout, err, d)
        _ = fmt.print(sys.stdout, " (%)\n", d.op == .wait)
        return
    }
    s := ""
    unsafe { s, _ = str.view_bytes(out.stdout) }
    _ = fmt.print(sys.stdout, "% % %", out.status.code, out.status.signal, fmt.quoted(s))
    _ = fmt.print(sys.stdout, "\n")
    mem.free_slice(sys.alloc, out.stdout)
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "first\n")
    a1 := [2]string.{ "a", "b c" }
    run(sys, proc.Command.{ path = "/bin/echo", args = a1[..] }, 100)
    run(sys, proc.Command.{ path = "echo", args = a1[..1] }, 100)
    a2 := [2]string.{ "-c", "echo $W_V; exit 7" }
    env := [1]string.{ "W_V=v" }
    run(sys, proc.Command.{ path = "/bin/sh", args = a2[..], env = env[..] }, 100)
    a3 := [2]string.{ "-c", "pwd" }
    run(sys, proc.Command.{ path = "/bin/sh", args = a3[..], dir = "/" }, 100)
    a4 := [2]string.{ "-c", "kill -9 $$" }
    run(sys, proc.Command.{ path = "/bin/sh", args = a4[..] }, 100)
    a5 := [2]string.{ "-c", "echo e >&2; echo o" }
    run(sys, proc.Command.{ path = "/bin/sh", args = a5[..], stderr = .null }, 100)
    a6 := [1]string.{ "0123456789" }
    run(sys, proc.Command.{ path = "/bin/echo", args = a6[..] }, 5)
    run(sys, proc.Command.{ path = "/no/such/program" }, 100)
    run(sys, proc.Command.{ path = "/bin/echo", dir = "/no/such/dir" }, 100)
    _, e1, d1 := proc.spawn(sys.process, proc.Command.{ path = "" })
    _ = fmt.print(sys.stdout, "empty: % %\n", error_name(e1), d1.op == .spawn)
    c, e2 := proc.spawn(sys.process, proc.Command.{ path = "/bin/cat", stdin = .pipe, stdout = .pipe })
    m := [3]u8.{ 'x', 'y', '\n' }
    _ = fs.write(c.fs, c.stdin, m[..])
    _ = fs.close(c.fs, c.stdin)
    buf: [16]u8
    n, _ := fs.read(c.fs, c.stdout, buf[..])
    _ = fs.close(c.fs, c.stdout)
    st, e3 := proc.wait(sys.process, c)
    _, e4, d4 := proc.wait(sys.process, c)
    _ = fmt.print(sys.stdout, "cat: % % % % % % % %\n", error_name(e2), n, error_name(e3), st.code, error_name(e4), d4.op == .wait, d4.path == "", c.fs == sys.fs)
    a7 := [1]string.{ "last" }
    c2, _ := proc.spawn(sys.process, proc.Command.{ path = "/bin/echo", args = a7[..] })
    _, _ = proc.wait(sys.process, c2)
    return 0
}
