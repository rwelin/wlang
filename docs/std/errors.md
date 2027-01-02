# std/errors

Showing an error with its detail, causes, and lists of
errors (spec §18.4).

`show(w, err, d)` writes any error and detail: the formatter that the
detail type names with `#tag errors.shown_by(D, f)`, or else the error's
message and the detail's fields, then one `caused by:` line per cause.
A layer that returns an error of its own keeps the one it handles as an
`errors.Cause(D)` field of its detail; `is`, `find`, `depth` and
`show_level` look through those causes, and a `List(D)` collects
several errors in the caller's storage. Nothing here allocates: a
detail is a value, and its causes are nested inside it.

`trace` and `write_trace` read the error-return trace (spec §10.4): the
`return`s that the error being handled passed through, newest first,
back to where it was created.

```
  ConfigDetail { path = "app.ini", cause = Cause { err = NotFound, d = fs.Detail { … } } }
  level 0: cannot read the configuration .{path = "app.ini"}    (no formatter: message, fields)
  level 1:   caused by: open app.ini: not found                 (fs.Detail's formatter)
```

The walk through a detail is generated per detail type, at compile
time: it visits the detail, then in order the `pub` fields of structs,
the payload of a union's active variant, an optional's payload, the
elements of fixed-size arrays and the detail of every `Cause` whose
error is not `ok`. It does not follow pointers, slices, strings, `any`,
function values or `distinct` types. Each level holds at most one
`Cause` (several errors belong in a `List`), and only in `pub` fields;
a detail type that breaks either rule is rejected when `is`, `find`,
`depth`, `show_level` or `show` is instantiated for it.

Declarations: [`Writer`](#writer) · [`ShownBy`](#shownby) · [`shown_by`](#shown_by) · [`Cause`](#cause) · [`show`](#show) · [`show_one`](#show_one) · [`is`](#is) · [`find`](#find) · [`depth`](#depth) · [`show_level`](#show_level) · [`List`](#list) · [`list`](#list-1) · [`add`](#add) · [`first`](#first) · [`show_list`](#show_list) · [`Kind`](#kind) · [`Entry`](#entry) · [`trace`](#trace) · [`write_trace`](#write_trace)

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`core.Writer`).

## `ShownBy`

```w
pub ShownBy :: fn($D: type) -> type
```

The type of the tag that names the formatter of detail type D: a
struct whose field `f` is the formatter (`core.ShownBy`).

## `shown_by`

```w
pub shown_by :: fn($D: type, f: fn(w: *Writer, err: Error, d: D) -> Error) -> ShownBy(D)
```

Returns the tag that makes f the formatter of detail type D, for
`#tag errors.shown_by(Detail, show)` on the declaration of `Detail`
(`core.shown_by`).

f writes one level, the error err with its detail d, on one line and
without a newline, and returns the writer's error; `show` adds the
causes.

Example:

```w
// A module's detail type, shown by its own formatter.
BadLine :: error "malformed line"
#tag errors.shown_by(LineDetail, show_line)
LineDetail :: struct { pub line: int }
show_line :: fn(w: *errors.Writer, err: Error, d: LineDetail) -> Error {
    return fmt.print(w, "line %: %", d.line, error_message(err))
}

b := str.builder(sys.alloc)
defer str.builder_release(&b)
w := str.builder_writer(&b)
e := errors.show(&w, BadLine, LineDetail.{ line = 3 })
assert(e == ok)
out := str.finish(&b)
defer str.free(sys.alloc, out)
assert(out == "line 3: malformed line")
```

## `Cause`

```w
pub Cause :: fn($D: type) -> type
```

A cause: an error and its detail, kept as a field of the detail of the
error that replaced it.

A layer that handles an error by returning one of its own keeps the
original here: `return _, ConfigUnreadable, .{ path = p, cause = .{ err
= err, d = d } }`. The zero value (`err` is `ok`) means "no cause", and
the walk skips it.

Example:

```w
// A layer that returns an error of its own keeps the one it handled.
ConfigUnreadable :: error "cannot read the configuration"
LoadDetail :: struct {
    pub path:  string
    pub cause: errors.Cause(fs.Detail)
}
load :: fn(f: *fs.Fs, a: *Allocator, p: string) -> ([]u8, Error(LoadDetail)) {
    data := fs.read_all(f, a, p) else err, d {
        return _, ConfigUnreadable, .{ path = p, cause = .{ err = err, d = d } }
    }
    return data, ok
}

m := testing.mem_files(sys.alloc)
defer testing.mem_files_release(&m)
f := testing.fs(&m)
_, err, d := load(&f, sys.alloc, "app.ini")
assert(err == ConfigUnreadable && errors.is(err, d, fs.NotFound) && errors.depth(d) == 2)
if fd := errors.find(d, fs.Detail) { assert(fd.op == .open) }
b := str.builder(sys.alloc)
defer str.builder_release(&b)
w := str.builder_writer(&b)
e := errors.show(&w, err, d)
assert(e == ok)
out := str.finish(&b)
defer str.free(sys.alloc, out)
assert(out == "cannot read the configuration .{path = \"app.ini\"}\n  caused by: open app.ini: not found")
```

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: $D) -> Error
```

Writes err and its detail d to w, then each cause on a line of its own
that starts with two spaces and `caused by: `.

A level is written by the formatter that its detail type names with a
`ShownBy` tag; for `NoDetail`, and a struct with no `pub` fields other
than causes, as `error_message(err)`; otherwise as `error_message(err)`, a
space and the detail's `pub` fields as `.{name = value, …}` (a union as
`.variant` or `.variant(payload)`, an optional as `none` or its
payload, an array as `[a, b]`), without its causes, the other values as
`fmt.write_any` writes them (inside these, strings and runes quoted and
enums as `.name`, as in `fmt`'s aggregates). For `ok` it writes
`no error`.
No newline is written after the last line.

Errors: the writer's.

## `show_one`

```w
pub show_one :: fn(w: *Writer, err: Error, d: $D) -> Error
```

Writes err and its detail d to w as `show` writes its first line,
without the causes.

Errors: the writer's.

## `is`

```w
pub is :: fn(err: Error, d: $D, target: Error) -> bool
    requires target != ok
```

Reports whether err is target, or a cause in d has the error target.

Pure.

## `find`

```w
pub find :: fn(d: $D, $T: type) -> ?T
```

Returns the first value of type T in d, in the order of the walk (d
itself first, then the values inside it and inside its causes), or
none.

Pure.

## `depth`

```w
pub depth :: fn(d: $D) -> int
```

Returns the number of levels of an error with detail d: 1 and one for
each cause whose error is not `ok`.

Pure.

## `show_level`

```w
pub show_level :: fn(w: *Writer, err: Error, d: $D, i: int) -> (level: Error, write_err: Error)
    requires 0 <= i && i < depth(d)
```

Writes level i of err and its detail d to w, as `show_one` writes it,
and returns that level's error: level 0 is err with d, level k the k-th
cause of the walk. For structured logs, one level at a time.

Errors: the writer's (write_err).

## `List`

```w
pub List :: fn($D: type) -> type
```

Several errors with details of type D, kept in the caller's storage:
the first `n` of `items` are recorded, and `dropped` counts those that
did not fit.

Example:

```w
buf: [8]errors.Cause(LineDetail)
l := errors.list(buf[..])
for n in [3]int.{ 2, 5, 9 } { errors.add(&l, BadLine, .{ line = n }) }
assert(errors.first(&l) == BadLine)
b := str.builder(sys.alloc)
defer str.builder_release(&b)
w := str.builder_writer(&b)
e := errors.show_list(&w, &l)
assert(e == ok)
out := str.finish(&b)
defer str.free(sys.alloc, out)
assert(out == "line 2: malformed line\nline 5: malformed line\nline 9: malformed line")
```

## `list`

```w
pub list :: fn(buf: []Cause($D)) -> List(D)
    requires len(buf) > 0
```

Returns an empty list that records into buf.

buf must outlive the list.

## `add`

```w
pub add :: fn(l: *List($D), err: Error, d: D)
    requires err != ok
```

Records err with its detail d in l, or counts it in l.dropped when l
is full.

## `first`

```w
pub first :: fn(l: *List($D)) -> Error
```

Returns the first error recorded in l, or ok if l is empty.

Pure.

## `show_list`

```w
pub show_list :: fn(w: *Writer, l: *List($D)) -> Error
```

Writes the errors recorded in l to w, each as `show` writes it, on
lines of their own, then `and N more` when N errors were dropped. No
newline is written after the last line.

Errors: the writer's.

## `Kind`

```w
pub Kind :: enum { origin; during; propagate; spawn }
```

The kind of an entry: where an error was created (`origin`), created
while another was being handled (`during`: the entries after it are the
handled error's), passed up (`propagate`), or ended a task (`spawn`).

## `Entry`

```w
pub Entry :: struct { pub kind: Kind; pub code: Error; pub loc: diag.Loc; pub function: string }
```

One entry of a trace: its kind, the error, the location of its `return`
(of the capability member, for an error of the runtime; empty for
`spawn`) and the display name of the function that contains it (of the
member; of the task's entry function for `spawn`).

## `trace`

```w
pub trace :: fn(buf: []Entry) -> (entries: []Entry, incomplete: bool)
```

Returns the trace of the error being handled, newest first, in buf (at
most len(buf) entries), and whether it is incomplete: its older records
were lost (only the last 32 are kept), or it did not fit in buf. With no
error being handled it returns no entries and false.

## `write_trace`

```w
pub write_trace :: fn(w: *Writer) -> Error
```

Writes the trace of the error being handled (`trace`), one entry per
line, each beginning with four spaces: the function, the location, the
error where it changes, `(origin)` at the origin; `while handling:`
after a `during` entry; `… earlier entries lost` when it is incomplete.
With no error being handled it writes nothing.

Errors: the writer's.

