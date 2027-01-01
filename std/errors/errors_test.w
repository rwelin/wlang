// The tests of std/errors (std/STYLE.md §12).
str :: import "std/str"
core :: import "std/core"
fmt :: import "std/fmt"
io  :: import "std/io"
fs  :: import "std/fs"

BadLine  :: error "malformed line"
NoConfig :: error "cannot read the configuration"
Failed   :: error "the step failed"

#tag shown_by(LineDetail, show_line)
LineDetail :: struct { pub line: int; pub col: int }
show_line :: fn(w: *Writer, err: Error, d: LineDetail) -> Error {
    return fmt.print(w, "line %: %", d.line, error_message(err))
}

ConfigDetail :: struct {
    pub path:  string
    pub cause: Cause(fs.Detail)
}

Step :: union {
    none_
    parse: Cause(LineDetail)
    wrapped: ConfigDetail
    plain: int
}

Outer :: struct {
    pub step:  Step
    pub maybe: ?int
    hidden:    int          // not shown: std/errors cannot read it
}

Deep :: struct { pub at: [1]Cause(ConfigDetail) }
Opt :: struct { pub opt: ?Cause(LineDetail) }

Pair :: struct { pub a: int; pub cause: Cause(LineDetail); pub b: bool }

Color :: enum { red; green }
Name :: distinct string
Parts :: struct {
    pub s: string
    pub r: rune
    pub c: Color
    pub n: Name
    pub o: ?string
    pub a: [2]Color
}

// The text that f writes.
text :: fn(a: *Allocator, f: fn(w: *Writer) -> Error) -> string {
    b := str.builder(a)
    w := str.builder_writer(&b)
    e := f(&w)
    assert(e == ok)
    return str.finish(&b)
}

expect :: fn(a: *Allocator, f: fn(w: *Writer) -> Error, want: string) {
    got := text(a, f)
    defer str.free(a, got)
    assert(got == want, "got %", got)
}

config :: fn() -> ConfigDetail {
    return .{ path = "app.ini", cause = .{ err = fs.NotFound, d = .{ op = .open, path = "app.ini" } } }
}

test "show: a tagged formatter, the fallback, NoDetail, ok" (sys: *System) {
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, BadLine, LineDetail.{ line = 3, col = 1 }) }, "line 3: malformed line")
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, BadLine, NoDetail.{}) }, "malformed line")
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, BadLine, 7) }, "malformed line 7")
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, ok, LineDetail.{}) }, "no error")
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, Failed, Pair.{ a = 2, b = true }) }, "the step failed .{a = 2, b = true}")
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, Failed, Step.plain(4)) }, "the step failed .plain(4)")
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, Failed, Step.none_) }, "the step failed .none_")
}

parts :: fn() -> Parts {
    return .{ s = "a \"b\"", r = 'x', c = .green, n = cast(Name, "n"), o = "o", a = .{ .red, .green } }
}

test "show: the fallback writes parts as fmt writes them" (sys: *System) {
    want := "the step failed .{s = \"a \\\"b\\\"\", r = 'x', c = .green, n = \"n\", o = \"o\", a = [.red, .green]}"
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, Failed, parts()) }, want)
    f := text(sys.alloc, fn(w: *Writer) -> Error { return fmt.print(w, "% %", error_message(Failed), parts()) })
    defer str.free(sys.alloc, f)
    assert(f == want, "fmt wrote %", f)
    // at the top, as fmt writes an argument: verbatim, bare
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, Failed, "as is") }, "the step failed as is")
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, Failed, Color.red) }, "the step failed red")
}

test "show: causes, one line each" (sys: *System) {
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, NoConfig, config()) },
        "cannot read the configuration .{path = \"app.ini\"}\n  caused by: open app.ini: not found")
    expect(sys.alloc, fn(w: *Writer) -> Error {
        return show(w, Failed, Outer.{ step = .wrapped(config()) })
    }, "the step failed .{step = .wrapped(.{path = \"app.ini\"}), maybe = none}\n  caused by: open app.ini: not found")
    expect(sys.alloc, fn(w: *Writer) -> Error {
        return show(w, Failed, Step.parse(.{ err = BadLine, d = .{ line = 9 } }))
    }, "the step failed .parse\n  caused by: line 9: malformed line")
    expect(sys.alloc, fn(w: *Writer) -> Error {
        return show(w, Failed, Deep.{ at = .{ .{ err = NoConfig, d = config() } } })
    }, "the step failed\n  caused by: cannot read the configuration .{path = \"app.ini\"}\n  caused by: open app.ini: not found")
    // a cause whose error is ok is no cause
    expect(sys.alloc, fn(w: *Writer) -> Error { return show(w, Failed, Pair.{ a = 1 }) }, "the step failed .{a = 1, b = false}")
}

test "show_one, depth and show_level" (sys: *System) {
    expect(sys.alloc, fn(w: *Writer) -> Error { return show_one(w, NoConfig, config()) }, "cannot read the configuration .{path = \"app.ini\"}")
    d := Deep.{ at = .{ .{ err = NoConfig, d = config() } } }
    assert(depth(d) == 3 && depth(Opt.{ opt = .{ err = BadLine } }) == 2 && depth(Opt.{}) == 1 && depth(config()) == 2 && depth(7) == 1 && depth(Pair.{}) == 1)
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    codes: [3]Error
    for i in 0..depth(d) {
        code, e := show_level(&w, Failed, d, i)
        assert(e == ok)
        codes[i] = code
        _ = io.write_str(&w, "|")
    }
    assert(codes[0] == Failed && codes[1] == NoConfig && codes[2] == fs.NotFound)
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "the step failed|cannot read the configuration .{path = \"app.ini\"}|open app.ini: not found|", "%", out)
}

test "is and find" (sys: *System) {
    d := Outer.{ step = .wrapped(config()) }
    assert(is(Failed, d, Failed) && is(Failed, d, fs.NotFound) && !is(Failed, d, BadLine))
    assert(!is(Failed, Outer.{ step = .plain(1) }, fs.NotFound))
    if fd := find(d, fs.Detail) {
        assert(fd.path == "app.ini" && fd.op == .open)
    } else {
        assert(false, "no fs.Detail")
    }
    if c := find(d, ConfigDetail) { assert(c.path == "app.ini") } else { assert(false) }
    assert(find(d, LineDetail) == none && find(Outer.{ step = .plain(1) }, fs.Detail) == none)
    if n := find(Outer.{ step = .plain(5) }, int) { assert(n == 5) } else { assert(false) }
    // d itself comes first
    if x := find(7, int) { assert(x == 7) } else { assert(false) }
    // a cause with ok is skipped with its subtree
    assert(find(Pair.{ a = 1 }, LineDetail) == none)
    dp := Opt.{ opt = .{ err = BadLine, d = .{ line = 2 } } }
    if l := find(dp, LineDetail) { assert(l.line == 2) } else { assert(false) }
    assert(is(Failed, dp, BadLine) && !is(Failed, dp, NoConfig))
}

test "List" (sys: *System) {
    buf: [2]Cause(LineDetail)
    l := list(buf[..])
    assert(first(&l) == ok)
    add(&l, BadLine, .{ line = 1 })
    add(&l, Failed, .{ line = 2 })
    add(&l, Failed, .{ line = 3 })
    add(&l, Failed, .{ line = 4 })
    assert(first(&l) == BadLine && l.n == 2 && l.dropped == 2)
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    e := show_list(&w, &l)
    assert(e == ok)
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "line 1: malformed line\nline 2: the step failed\nand 2 more", "%", out)
}

test "the writer's error" (sys: *System) {
    n := 0
    u := io.unsupported_writer(to_any(&n))
    e1 := show(&u, NoConfig, config())
    e2 := show(&u, BadLine, 3)
    assert(e1 == io.Unsupported && e2 == io.Unsupported)
    code, e := show_level(&u, NoConfig, config(), 1)
    assert(code == fs.NotFound && e == io.Unsupported)
}

proc   :: import "std/proc"
time   :: import "std/time"
cli    :: import "std/cli"
path   :: import "std/path"
bin    :: import "std/bin"
hex    :: import "std/encoding/hex"
base64 :: import "std/encoding/base64"
utf16  :: import "std/encoding/utf16"

// Does show write for err and d what the module's own formatter f writes?
same :: fn(a: *Allocator, err: Error, d: $D, f: fn(w: *Writer, err: Error, d: D) -> Error) -> bool {
    b1 := str.builder(a)
    w1 := str.builder_writer(&b1)
    e1 := show(&w1, err, d)
    s1 := str.finish(&b1)
    defer str.free(a, s1)
    b2 := str.builder(a)
    w2 := str.builder_writer(&b2)
    e2 := f(&w2, err, d)
    s2 := str.finish(&b2)
    defer str.free(a, s2)
    return e1 == ok && e2 == ok && s1 == s2 && len(s1) > 0
}

test "std's details are shown by their modules' formatters" (sys: *System) {
    a := sys.alloc
    r1 := same(a, fs.NotFound, fs.Detail.{ op = .list_dir, path = "d" }, fs.show)
    assert(r1)
    r2 := same(a, fs.NotFound, core.FsDetail.{}, core.show_fs)
    assert(r2)
    r3 := same(a, proc.NotFound, proc.Detail.{ op = .spawn, path = "cc" }, proc.show)
    assert(r3)
    r4 := same(a, str.InvalidUtf8, str.Detail.{ offset = 4 }, str.show)
    assert(r4)
    r5 := same(a, time.InvalidData, time.Detail.{ offset = 2, expected = "a digit" }, time.show)
    assert(r5)
    r6 := same(a, cli.UnknownFlag, cli.Detail.{}, cli.show)
    assert(r6)
    r7 := same(a, path.InvalidData, path.Detail.{}, path.show)
    assert(r7)
    r8 := same(a, bin.InvalidData, bin.Detail.{}, bin.show)
    assert(r8)
    r9 := same(a, hex.InvalidData, hex.Detail.{}, hex.show)
    assert(r9)
    r10 := same(a, base64.InvalidData, base64.Detail.{}, base64.show)
    assert(r10)
    r11 := same(a, utf16.InvalidData, utf16.Detail.{}, utf16.show)
    assert(r11)
}
