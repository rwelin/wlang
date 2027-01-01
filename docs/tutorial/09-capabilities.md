# 9. Capabilities

Chapter 1 said that `main` receives everything the program may do in
`sys`. This chapter uses those capabilities for real work: files,
standard input, the environment. It then shows the reward for passing
them explicitly: you can test code that does I/O without doing any.

## A word counter

<!-- example: 09-capabilities/wc.w -->
```w
fmt :: import "std/fmt"
fs  :: import "std/fs"
io  :: import "std/io"
mem :: import "std/mem"

Counts :: struct {
    lines:   int
    words:   int
    bytes:   int
    in_word: bool
}

// Counts data, which may be one piece of a longer stream.
add :: fn(c: *Counts, data: []u8) {
    for b in data {
        c.bytes += 1
        if b == '\n' {
            c.lines += 1
        }
        space := b == ' ' || b == '\n' || b == '\t'
        if !space && !c.in_word {
            c.words += 1
        }
        c.in_word = !space
    }
}

// Reads r to its end. All this function can do is read from r.
count_stream :: fn(r: *io.Reader) -> (Counts, Error) {
    c := Counts.{}
    buf : [4096]u8
    while true {
        n := io.read(r, buf[..]) else return
        if n == 0 {
            return c, ok
        }
        add(&c, buf[..n])
    }
}

report :: fn(w: *io.Writer, c: Counts, name: string) {
    _ = fmt.print(w, "% % % %\n", c.lines, c.words, c.bytes, name)
}

main :: fn(sys: *System) -> int {
    if len(sys.args) == 1 {
        c, err := count_stream(sys.stdin)
        if err != ok {
            _ = fmt.print(sys.stderr, "wc: %\n", error_message(err))
            return 1
        }
        report(sys.stdout, c, "-")
        return 0
    }
    status := 0
    for path in sys.args[1..] {
        data, err, d := fs.read_all(sys.fs, sys.alloc, path)
        if err != ok {
            _ = io.write_str(sys.stderr, "wc: ")
            _ = fs.show(sys.stderr, err, d)
            _ = io.write_str(sys.stderr, "\n")
            status = 1
            continue
        }
        defer mem.free_slice(sys.alloc, data)
        c := Counts.{}
        add(&c, data)
        report(sys.stdout, c, path)
    }
    return status
}
```

The file `sonnet.txt` sits next to the program:

<!-- output: 09-capabilities/wc.out -->
```console
$ printf 'one two\nthree\n' | w1 run wc.w
2 3 14 -
$ w1 run wc.w sonnet.txt missing.txt
2 15 83 sonnet.txt
wc: open missing.txt: not found
[exit status 1]
```

Look at the signatures before the bodies:

- `add` takes a `*Counts` and some bytes. It can't do any I/O at all.
- `count_stream` takes an `*io.Reader`, so all it can do is read from
  that reader. Given `sys.stdin`, it reads standard input; given another
  reader, it reads that.
- `report` can write to one writer.
- Only `main` has the whole `*System`, and it hands each function the
  part it needs: `sys.stdin`, `sys.stdout`, or `sys.fs` and `sys.alloc`
  for `fs.read_all`.

A function that needs several capabilities takes each as a parameter,
in a fixed order that the whole standard library follows: the
capabilities first, then the allocator, then the inputs, as in
`fs.read_all(sys.fs, sys.alloc, path)`.

`io.read` fills as much of the buffer as it can and returns the count,
which is 0 at the end of the stream. `buf[..n]` is the part it filled.
(`count_stream` reads in pieces, so it works on input of any size.
To read a whole stream into memory instead, `io.read_all(r, a, limit)`
does it.)
`fs.read_all` reads a whole file into memory from the allocator it is
given, and its errors carry an `fs.Detail` with the operation and the
path, which `fs.show` prints.

To read text line by line, and to write many small pieces without a
system call for each, `std/bufio` puts a buffer in front of a reader or
a writer:

<!-- example: 09-capabilities/numbered.w -->
```w
bufio :: import "std/bufio"
fmt   :: import "std/fmt"

main :: fn(sys: *System) -> int {
    inbuf : [4096]u8
    outbuf : [4096]u8
    input := bufio.input(sys.stdin, inbuf[..])
    output := bufio.output(sys.stdout, outbuf[..])
    w := bufio.output_writer(&output)
    n := 0
    while true {
        line, err := bufio.read_line(&input)     // a view of inbuf
        if err == bufio.End { break }
        if err != ok {
            _ = fmt.print(sys.stderr, "numbered: %\n", error_message(err))
            return 1
        }
        n += 1
        // An error here sticks in output, and flush reports it.
        _ = fmt.print(&w, "% ", fmt.pad(3, n))
        _ = bufio.write(&output, line)
        _ = bufio.write_str(&output, "\n")
    }
    bufio.flush(&output) else err {
        _ = fmt.print(sys.stderr, "numbered: %\n", error_message(err))
        return 1
    }
    return 0
}
```

<!-- output: 09-capabilities/numbered.out -->
```console
$ printf 'one\ntwo\n\nfour\n' | w1 run numbered.w
  1 one
  2 two
  3 
  4 four
```

- `bufio.input(r, buf)` reads `r` through `buf`, a buffer the caller
  provides (here a local array), and `bufio.read_line` returns each line
  as a view of the buffer, valid until the next call; `bufio.End` marks
  the end of the input.
- `bufio.output(w, buf)` collects writes in `buf`; `bufio.write`
  writes bytes to it, such as the line, which is a `[]u8`, and
  `bufio.output_writer` makes an `io.Writer` of it for `fmt.print`.
- A buffered output's errors are **sticky**: after the first failure,
  every later write returns the same error, and so does `bufio.flush`.
  So it is enough to check the `flush` at the end; the `_ =` on each
  print is safe, not careless.

Without a buffer, `fmt.Out` gives any writer the same sticky error:
`fmt.put` writes like `fmt.print` but returns nothing, does nothing
after the first failed write, and `fmt.out_error` returns that failure
once, at the end, where the program decides its exit status:

<!-- example: 09-capabilities/out.w -->
```w
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    o := fmt.out(sys.stdout)
    for i in 1..4 {
        fmt.put(&o, "line %\n", i)
    }
    fmt.out_error(&o) else err {
        _ = fmt.print(sys.stderr, "out: %\n", error_message(err))
        return 1
    }
    return 0
}
```

<!-- output: 09-capabilities/out.out -->
```console
$ w1 run out.w
line 1
line 2
line 3
```

`sys.stdout` itself is buffered by the runtime, so a write to it can
succeed although the output is lost later, when the buffer is written
out. The runtime catches that case at exit: if any write of `stdout`
failed, it prints a line such as `./out: write error: No space left
on device` (the program's name first) on `stderr` and exits with
status 1 instead of 0, as most command-line tools do.

`sys.fs` is the real file system and `sys.clock` the real clock
(`time.monotonic_ns`, `time.wall_ns`). The environment is reached
through `sys.process`:

<!-- example: 09-capabilities/env.w -->
```w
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
```

<!-- output: 09-capabilities/env.out -->
```console
$ GREETING=hej w1 run env.w
hej, world
$ w1 run env.w
hello, world
```

`proc.env` returns a `?string`: the variable may not exist.

`sys.process` also starts other programs. `proc.run` runs a command,
collects what it writes to its standard output (at most a limit you
give, here 4096 bytes), and waits for it to end. A path without a `/`
is looked up in `PATH`:

<!-- example: 09-capabilities/run.w -->
```w
fmt  :: import "std/fmt"
mem  :: import "std/mem"
proc :: import "std/proc"
str  :: import "std/str"

main :: fn(sys: *System) -> int {
    args := [1]string.{ "-s" }
    cmd := proc.Command.{ path = "uname", args = args[..] }
    out, err, d := proc.run(sys.process, sys.alloc, cmd, 4096)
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
```

<!-- output: 09-capabilities/run.out -->
```console
$ w1 run run.w
uname says Linux (exit 0)
```

`proc.spawn` and `proc.wait` are the two steps `proc.run` is made of,
for when you want to write to the child, read its output as it comes, or
run several at once. A fake `Process` for tests is in `std/testing`
(`testing.fake_process`), and `sys.random` gives random bytes
(`std/random` turns them into numbers).

## What a capability is

A capability is an ordinary struct of a `data: any` and some function
values. This is `io.Writer`, from `std/core`:

```w
Writer :: struct {
    data:      any
    write:     fn(data: any, b: []u8) -> Error
    write_str: fn(data: any, s: string) -> Error
}
```

`io.write_str(w, s)` is a plain function that calls
`w.write_str(w.data, s)`. `any` is a checked reference to a value of
any type, together with its type: `to_any(p)` makes one from a pointer
`p`, and `from_any(T, a)` gets the `*T` back, trapping if the value is
not a `T`. Since function values can't capture anything (there are no
closures), `data` is where an implementation keeps its state.

That's all there is to runtime polymorphism in W. It is a vtable you
can see: what Go builds for an interface value, Rust for a
`&dyn Trait`, and Zig writes by hand for `std.mem.Allocator`. There are
no interfaces, traits or virtual methods: a struct of functions is
enough, and you can see exactly what it holds.

## Testing with fakes

Because a capability is just a struct, anyone can make one. Here is a
fake writer that behaves like a full disk: it accepts a number of
bytes, then fails. With it, the error path of `greet` runs without
filling a disk:

<!-- example: 09-capabilities/full.w -->
```w
fmt :: import "std/fmt"
io  :: import "std/io"

// Writes one line per name. All it can do is write to w.
greet :: fn(w: *io.Writer, names: []string) -> Error {
    for name in names {
        fmt.print(w, "hello, %!\n", name) else err { return err }
    }
    return ok
}

DiskFull :: error "disk full"

// The state of a fake writer that accepts limit bytes, then fails.
Full :: struct {
    limit:   int
    written: int
}

take :: fn(f: *Full, n: int) -> Error {
    if f.written + n > f.limit { return DiskFull }
    f.written += n
    return ok
}

full_write :: fn(data: any, b: []u8) -> Error {
    return take(from_any(Full, data), len(b))
}

full_write_str :: fn(data: any, s: string) -> Error {
    return take(from_any(Full, data), len(s))
}

main :: fn(sys: *System) -> int {
    names := [_]string.{ "Ada", "Grace", "Barbara" }
    _ = greet(sys.stdout, names[..])

    state := Full.{ limit = 30 }
    w := io.Writer.{ data = to_any(&state), write = full_write, write_str = full_write_str }
    err := greet(&w, names[..])
    _ = fmt.print(sys.stdout, "on a full disk: %, after % bytes\n", error_message(err), state.written)
    return 0
}
```

<!-- output: 09-capabilities/full.out -->
```console
$ w1 run full.w
hello, Ada!
hello, Grace!
hello, Barbara!
on a full disk: disk full, after 26 bytes
```

`Full` is the fake's state, and `full_write` and `full_write_str` are
its two members, which find the state again with `from_any`.

```
    w: io.Writer                              state: Full
    +------------------------------+          +-----------+
    | data      ---------------------------> | limit     |
    | write     = full_write       |          | written   |
    | write_str = full_write_str   |          +-----------+
    +------------------------------+

    io.write_str(&w, s)   calls   w.write_str(w.data, s)
```

To record what a function writes, you don't need to write a fake:
`str.builder_writer(&b)` is a writer that appends to a `str.Builder`,
and `io.list_writer(&l)` one that appends to a `list.List(u8)`.

A fake file system is the same idea with more members. Here is a
function that reads a file, tested against a fake file system with a
single file:

<!-- example: 09-capabilities/fakefs.w -->
```w
fs  :: import "std/fs"
mem :: import "std/mem"

// The number of lines of a file. It reads files through f and nothing else.
count_lines :: fn(f: *fs.Fs, a: *Allocator, path: string) -> (int, Error(fs.Detail)) {
    data := fs.read_all(f, a, path) else return
    defer mem.free_slice(a, data)
    n := 0
    for b in data {
        if b == '\n' { n += 1 }
    }
    return n, ok
}

// A file system with one file, "notes.txt", whose contents are text.
OneFile :: struct {
    text: string
    pos:  int
}

one_open :: fn(data: any, path: string, mode: fs.OpenMode) -> (fs.File, Error(fs.Detail)) {
    if path != "notes.txt" {
        return _, fs.NotFound, .{ op = .open, path = path }
    }
    from_any(OneFile, data).pos = 0
    return .{ handle = 1 }, ok
}

one_size :: fn(data: any, file: fs.File) -> (int, Error(fs.Detail)) {
    return len(from_any(OneFile, data).text), ok
}

one_read :: fn(data: any, file: fs.File, buf: []u8) -> (int, Error(fs.Detail)) {
    s := from_any(OneFile, data)
    n := min(len(buf), len(s.text) - s.pos)
    for i in 0..n {
        buf[i] = s.text[s.pos + i]
    }
    s.pos += n
    return n, ok
}

fake_fs :: fn(state: *OneFile) -> fs.Fs {
    f := fs.unsupported(to_any(state))     // every member fails with Unsupported
    f.open = one_open
    f.size = one_size
    f.read = one_read
    return f
}

test "counts the lines of a file" (sys: *System) {
    state := OneFile.{ text = "one\ntwo\nthree\n" }
    f := fake_fs(&state)
    n, err := count_lines(&f, sys.alloc, "notes.txt")
    assert(err == ok)
    assert(n == 3, "got % lines", n)
}

test "a missing file is NotFound, with the path" (sys: *System) {
    state := OneFile.{ text = "" }
    f := fake_fs(&state)
    _, err, d := count_lines(&f, sys.alloc, "other.txt")
    assert(err == fs.NotFound)
    assert(d.op == .open && d.path == "other.txt")
}
```

<!-- output: 09-capabilities/fakefs.out -->
```console
$ w1 test fakefs.w
test "counts the lines of a file" ... ok
test "a missing file is NotFound, with the path" ... ok
2 passed, 0 failed
```

- `fs.unsupported(data)` returns an `Fs` whose members all fail with
  `fs.Unsupported`. The fake replaces only the members `fs.read_all`
  needs: `open`, `size` and `read` (its `close` still fails, and
  `read_all` ignores the result of closing a file it only read). Every capability module has such a
  constructor (`io.unsupported_writer`, `time.unsupported`,
  `proc.unsupported`), so a fake keeps working when a member is added to
  a capability later.
- `test "name" (sys: *System) { … }` declares a test, and `w1 test` runs
  them; chapter 11 is about tests. The test's `sys.alloc` checks that
  everything allocated is freed.
- `min(a, b)` is a builtin: the smaller of two numbers of the same type.
- `count_lines` is real code, unchanged. The tests run without touching
  the disk, can produce any error they like, and are deterministic.

The same works for every capability. A function that takes a
`*time.Clock` can be tested with a clock that returns whatever time the
test wants, and `std/testing` has ready-made fakes: an in-memory file
system (`testing.mem_files` and its `testing.fs`), a clock
(`testing.clock`) and a process (`testing.process`).

Compare that with a language where any function may open a file or read
the clock. There, the only way to know what a function touches is to
read it and everything it calls; a test has to replace global state or
use the real disk. In W, the signature tells you, and the caller decides.

## In short

- A capability is a struct of `data: any` and function values; you can
  build your own.
- Pass each function only the capabilities it needs: capabilities
  first, then the allocator, then the inputs.
- Fakes make I/O testable: a fake writer, file system or clock is a
  few lines.
- `to_any` and `from_any` move between a pointer and `any`.

## Exercises

1. Write `greeting(c: *time.Clock) -> string` ("good morning" before
   12:00 UTC, and so on) and test it with a fake clock of your own.
2. Write a writer that counts the lines written to it, and print the
   count after a few `fmt.print` calls.

Solutions: [chapter 9](solutions.md#chapter-9).

Next: [10. Modules and the standard library](10-modules.md).
