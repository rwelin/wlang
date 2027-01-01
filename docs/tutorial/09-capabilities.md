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
        n, err := io.read(r, buf[..])
        if err != ok {
            return _, err
        }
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

`io.read` fills as much of the buffer as it can and returns the count,
which is 0 at the end of the stream. `buf[..n]` is the part it filled.
(`count_stream` reads in pieces, so it works on input of any size.
To read a whole stream into memory instead, `io.read_all(r, a, limit)`
does it; `std/bufio` buffers a stream and reads it line by line.)
`fs.read_all` reads a whole file into memory from the allocator it is
given, and its errors carry an `fs.Detail` with the operation and the
path, which `fs.show` prints.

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
    write:     fn(data: any, bytes: []u8) -> Error
    write_str: fn(data: any, s: string) -> Error
}
```

`io.write_str(w, s)` is a plain function that calls
`w.write_str(w.data, s)`. `any` is a checked reference to a value of
any type, together with its type; `from_any(T, a)` gets a `*T` back,
and traps if the value is not a `T`. Since function values can't
capture anything (there are no closures), `data` is where an
implementation keeps its state.

That's all there is to runtime polymorphism in W. There are no
interfaces, traits or virtual methods: a struct of functions is enough,
and you can see exactly what it holds.

## Testing with fakes

Because a capability is just a struct, a test can build its own. Here is
a function that uses the file system, tested against a fake one with a
single file:

<!-- example: 09-capabilities/fakefs.w -->
```w
fs  :: import "std/fs"
mem :: import "std/mem"

// The number of lines of a file. It reads files through f and nothing else.
count_lines :: fn(f: *fs.Fs, a: *Allocator, path: string) -> (int, Error(fs.Detail)) {
    data, err, d := fs.read_all(f, a, path)
    if err != ok {
        return _, err, d
    }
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
- `count_lines` is real code, unchanged. The tests run without touching
  the disk, can produce any error they like, and are deterministic.

The same works for every capability. A function that takes a
`*time.Clock` can be tested with a clock that returns whatever time the
test wants; a function that takes an `*io.Writer` can be tested with a
writer that appends to a `str.Builder` and then compares the result.

Compare that with a language where any function may open a file or read
the clock. There, the only way to know what a function touches is to
read it and everything it calls; a test has to replace global state or
use the real disk. In W, the signature tells you, and the caller decides.

Next: [10. Modules and the standard library](10-modules.md).
