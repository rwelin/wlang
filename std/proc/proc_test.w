// The tests of std/proc (std/STYLE.md §12), on testing.fake_process.
testing :: import "std/testing"
mem :: import "std/mem"
str :: import "std/str"

// A fake program: echo writes its arguments; fail exits 3; big writes 100 bytes.
program :: fn(ctx: any, cmd: Command, out: *Writer) -> int {
    from_any(int, ctx).* += 1
    if cmd.path == "fail" { return 3 }
    if cmd.path == "big" {
        for i in 0..10 { _ = out.write_str(out.data, "0123456789") }
        return 0
    }
    for a, i in cmd.args {
        if i > 0 { _ = out.write_str(out.data, " ") }
        _ = out.write_str(out.data, a)
    }
    _ = out.write_str(out.data, "\n")
    return 0
}

test "run collects the output and the status" (sys: *System) {
    m := testing.mem_files(sys.alloc)
    defer testing.mem_files_release(&m)
    f := testing.mem_files_fs(&m)
    calls := 0
    vars := [1]string.{ "HOME=/home/w" }
    st := testing.fake_process_state(&m, vars[..], to_any(&calls), program)
    defer testing.fake_process_release(&st)
    p := testing.fake_process(&st)
    args := [2]string.{ "hello", "world" }
    out, err := run(&p, &f, sys.alloc, Command.{ path = "echo", args = args[..] }, 100)
    assert(err == ok && success(out.status) && calls == 1)
    s := ""
    unsafe { s, _ = str.view_bytes(out.stdout) }
    assert(s == "hello world\n")
    mem.free_slice(sys.alloc, out.stdout)
    out2, err2 := run(&p, &f, sys.alloc, Command.{ path = "fail" }, 100)
    assert(err2 == ok && !success(out2.status) && out2.status.code == 3 && len(out2.stdout) == 0)
    _, err3, d3 := run(&p, &f, sys.alloc, Command.{ path = "big" }, 99)
    assert(err3 == LimitExceeded && d3.op == .wait && d3.path == "big")
    home := env(&p, "HOME")
    path := env(&p, "PATH")
    if v := home { assert(v == "/home/w") } else { assert(false) }
    assert(path == none)
}

test "spawn and wait" (sys: *System) {
    m := testing.mem_files(sys.alloc)
    defer testing.mem_files_release(&m)
    calls := 0
    st := testing.fake_process_state(&m, []string.{}, to_any(&calls), program)
    defer testing.fake_process_release(&st)
    p := testing.fake_process(&st)
    c, err := spawn(&p, Command.{ path = "fail" })
    assert(err == ok && c.stdout.handle == 0)
    es, e2 := wait(&p, c)
    assert(e2 == ok && es.code == 3)
    _, e3, d3 := wait(&p, c)
    assert(e3 == InvalidArgument && d3.op == .wait)
}

test "absent members and show" (sys: *System) {
    n := 0
    p := unsupported(to_any(&n))
    _, e1, d1 := spawn(&p, Command.{ path = "cc" })
    assert(e1 == Unsupported && d1.op == .spawn && d1.path == "cc")
    _, e2, _ := wait(&p, Child.{ pid = 1 })
    x := env(&p, "x")
    assert(e2 == Unsupported && x == none)
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    e3 := show(&w, NotFound, d1)
    e4 := show(&w, InvalidArgument, Detail.{ op = .wait })
    assert(e3 == ok && e4 == ok)
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "spawn cc: not foundwait: invalid argument")
}
