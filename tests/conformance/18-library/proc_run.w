// rules: core.proc.spawn core.proc.wait std.proc.run std.proc.show
// kind: run
// Process.spawn and wait, and proc.run: PATH search, exit statuses and
// signals, environment, directory, stderr, missing programs and
// directories, a NUL in the path, the output limit, pipes both ways, a
// second wait, inherited stdout
proc :: import "std/proc"
fs :: import "std/fs"
fmt :: import "std/fmt"
mem :: import "std/mem"
str :: import "std/str"

show_run :: fn(sys: *System, label: string, cmd: proc.Command) {
    out, err, d := proc.run(sys.process, sys.alloc, cmd, 1 << 16)
    if err != ok {
        _ = fmt.print(sys.stdout, "%: ", label)
        _ = proc.show(sys.stdout, err, d)
        _ = fmt.print(sys.stdout, "\n")
        return
    }
    s := ""
    unsafe { s, _ = str.view_bytes(out.stdout) }
    _ = fmt.print(sys.stdout, "%: code % signal % output %", label, out.status.code, out.status.signal, fmt.quoted(s))
    _ = fmt.print(sys.stdout, "\n")
    mem.free_slice(sys.alloc, out.stdout)
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "before\n")
    hello := [2]string.{ "hello", "world" }
    show_run(sys, "echo", proc.Command.{ path = "/bin/echo", args = hello[..] })
    show_run(sys, "path search", proc.Command.{ path = "echo", args = hello[..1] })
    exit3 := [2]string.{ "-c", "exit 3" }
    show_run(sys, "exit 3", proc.Command.{ path = "/bin/sh", args = exit3[..] })
    kill := [2]string.{ "-c", "kill -9 $$" }
    show_run(sys, "killed", proc.Command.{ path = "/bin/sh", args = kill[..] })
    envs := [1]string.{ "W_X=forty-two" }
    echo_x := [2]string.{ "-c", "echo $W_X" }
    show_run(sys, "env", proc.Command.{ path = "/bin/sh", args = echo_x[..], env = envs[..] })
    pwd := [2]string.{ "-c", "basename \"$PWD\"; pwd -P > /dev/null" }
    show_run(sys, "dir", proc.Command.{ path = "/bin/sh", args = pwd[..], dir = "/" })
    errout := [2]string.{ "-c", "echo to-stderr >&2; echo to-stdout" }
    show_run(sys, "stderr null", proc.Command.{ path = "/bin/sh", args = errout[..], stderr = .null })
    show_run(sys, "missing", proc.Command.{ path = "/no/such/program" })
    show_run(sys, "missing in PATH", proc.Command.{ path = "no-such-program-w1" })
    _, enul, dnul := proc.spawn(sys.process, proc.Command.{ path = "a\x00b" })
    _ = fmt.print(sys.stdout, "nul: % %\n", error_name(enul), dnul.op == .spawn)
    show_run(sys, "bad dir", proc.Command.{ path = "/bin/echo", dir = "/no/such/dir" })
    big := [2]string.{ "-c", "i=0; while [ $i -lt 2000 ]; do echo 0123456789abcdef; i=$((i+1)); done" }
    show_limit(sys, big[..])
    // a pipe in and a pipe out
    c, err := proc.spawn(sys.process, proc.Command.{ path = "/bin/cat", stdin = .pipe, stdout = .pipe })
    if err != ok { return 1 }
    msg := [6]u8.{ 'p', 'i', 'p', 'e', 'd', '\n' }
    e1 := fs.write(c.fs, c.stdin, msg[..])
    e2 := fs.close(c.fs, c.stdin)
    buf: [64]u8
    n, e3 := fs.read(c.fs, c.stdout, buf[..])
    _ = fs.close(c.fs, c.stdout)
    st, e4 := proc.wait(sys.process, c)
    _ = fmt.print(sys.stdout, "cat: % % % % % code %\n", error_name(e1), error_name(e2), error_name(e3), n, error_name(e4), st.code)
    _, e5, _ := proc.wait(sys.process, c)
    _ = fmt.print(sys.stdout, "wait again: %\n", error_name(e5))
    // the child's output follows ours (inherited stdout)
    inherit := [1]string.{ "inherited" }
    c2, _ := proc.spawn(sys.process, proc.Command.{ path = "/bin/echo", args = inherit[..] })
    _, _ = proc.wait(sys.process, c2)
    _ = fmt.print(sys.stdout, "after\n")
    return 0
}

show_limit :: fn(sys: *System, args: []string) {
    _, err, d := proc.run(sys.process, sys.alloc, proc.Command.{ path = "/bin/sh", args = args }, 1000)
    _ = fmt.print(sys.stdout, "limit: % %\n", error_name(err), d.op == .wait)
}
