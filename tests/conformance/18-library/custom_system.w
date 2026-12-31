// rules: core.system.user core.cap.form core.writer.str
// kind: run
// a program can build its own capabilities: io.write_str calls the
// writer's write_str entry point (and never its byte entry point), and
// io.write calls write
fmt :: import "std/fmt"
io :: import "std/io"
Counter :: struct { strs: int; bytes: int; out: *io.Writer }
c_write :: fn(data: any, b: []u8) -> Error {
    c := from_any(Counter, data)
    c.bytes += len(b)
    return ok
}
c_write_str :: fn(data: any, s: string) -> Error {
    c := from_any(Counter, data)
    c.strs += 1
    return io.write_str(c.out, s)
}
show :: fn(w: *io.Writer) {
    _ = io.write_str(w, "via write_str\n")
}
main :: fn(sys: *System) -> int {
    c := Counter.{ out = sys.stdout }
    w := io.Writer.{ data = to_any(&c), write = c_write, write_str = c_write_str }
    s := System.{ args = sys.args, alloc = sys.alloc, stdin = sys.stdin, stdout = &w, stderr = sys.stderr,
                  fs = sys.fs, clock = sys.clock, process = sys.process, random = sys.random }
    show(s.stdout)
    buf := [3]u8.{ 1, 2, 3 }
    _ = io.write(&w, buf[..])
    _ = fmt.print(sys.stdout, "% %\n", c.strs, c.bytes)
    return 0
}
