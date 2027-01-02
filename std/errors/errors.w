// std/errors: showing an error with its detail, causes, and lists of
// errors (spec §18.4).
//
// `show(w, err, d)` writes any error and detail: the formatter that the
// detail type names with `#tag errors.shown_by(D, f)`, or else the error's
// message and the detail's fields, then one `caused by:` line per cause.
// A layer that returns an error of its own keeps the one it handles as an
// `errors.Cause(D)` field of its detail; `is`, `find`, `depth` and
// `show_level` look through those causes, and a `List(D)` collects
// several errors in the caller's storage. Nothing here allocates: a
// detail is a value, and its causes are nested inside it.
//
// `trace` and `write_trace` read the error-return trace (spec §10.4): the
// `return`s that the error being handled passed through, newest first,
// back to where it was created.
//
// ```
//   ConfigDetail { path = "app.ini", cause = Cause { err = NotFound, d = fs.Detail { … } } }
//   level 0: cannot read the configuration .{path = "app.ini"}    (no formatter: message, fields)
//   level 1:   caused by: open app.ini: not found                 (fs.Detail's formatter)
// ```
//
// The walk through a detail is generated per detail type, at compile
// time: it visits the detail, then in order the `pub` fields of structs,
// the payload of a union's active variant, an optional's payload, the
// elements of fixed-size arrays and the detail of every `Cause` whose
// error is not `ok`. It does not follow pointers, slices, strings, `any`,
// function values or `distinct` types. Each level holds at most one
// `Cause` (several errors belong in a `List`), and only in `pub` fields;
// a detail type that breaks either rule is rejected when `is`, `find`,
// `depth`, `show_level` or `show` is instantiated for it.
core  :: import "std/core"
fmt   :: import "std/fmt"
io    :: import "std/io"
value :: import "std/rt/value"
ast   :: import "std/ast"
diag  :: import "std/diag"
raw   :: import "std/raw"

// A sink of bytes (`core.Writer`).
pub Writer :: core.Writer

// The type of the tag that names the formatter of detail type D: a
// struct whose field `f` is the formatter (`core.ShownBy`).
pub ShownBy :: fn($D: type) -> type { return core.ShownBy(D) }

// Returns the tag that makes f the formatter of detail type D, for
// `#tag errors.shown_by(Detail, show)` on the declaration of `Detail`
// (`core.shown_by`).
//
// f writes one level, the error err with its detail d, on one line and
// without a newline, and returns the writer's error; `show` adds the
// causes.
pub shown_by :: fn($D: type, f: fn(w: *Writer, err: Error, d: D) -> Error) -> ShownBy(D) {
    return core.shown_by(D, f)
}

// The marker tag of `Cause`'s declaration, by which the walk recognises a
// cause.
CauseMark :: struct {}

// A cause: an error and its detail, kept as a field of the detail of the
// error that replaced it.
//
// A layer that handles an error by returning one of its own keeps the
// original here: `return _, ConfigUnreadable, .{ path = p, cause = .{ err
// = err, d = d } }`. The zero value (`err` is `ok`) means "no cause", and
// the walk skips it.
#tag CauseMark.{}
pub Cause :: fn($D: type) -> type {
    return struct {
        pub err: Error
        pub d:   D
    }
}

// What a walk does at each cause.
Walk :: enum { has; find; count; level; show }

// A detail type has more than one `Cause` in one level, or one in a field
// that is not `pub`.
BadDetail :: error "the detail type cannot be walked"

// Writes err and its detail d to w, then each cause on a line of its own
// that starts with two spaces and `caused by: `.
//
// A level is written by the formatter that its detail type names with a
// `ShownBy` tag; for `NoDetail`, and a struct with no `pub` fields other
// than causes, as `error_message(err)`; otherwise as `error_message(err)`, a
// space and the detail's `pub` fields as `.{name = value, …}` (a union as
// `.variant` or `.variant(payload)`, an optional as `none` or its
// payload, an array as `[a, b]`), without its causes, the other values as
// `fmt.write_any` writes them (inside these, strings and runes quoted and
// enums as `.name`, as in `fmt`'s aggregates). For `ok` it writes
// `no error`.
// No newline is written after the last line.
//
// Errors: the writer's.
pub show :: fn(w: *Writer, err: Error, d: $D) -> Error {
    e := show_one(w, err, d)
    if err == ok { return e }
    @walk_code(.show, D, D)
    return e
}

// Writes err and its detail d to w as `show` writes its first line,
// without the causes.
//
// Errors: the writer's.
pub show_one :: fn(w: *Writer, err: Error, d: $D) -> Error {
    if err == ok { return io.write_str(w, "no error") }
    S :: ast.type_tag(D, ShownBy(D))
    if s := S { return s.f(w, err, d) }
    @fallback(D)
}

// Reports whether err is target, or a cause in d has the error target.
//
// Pure.
pub is :: fn(err: Error, d: $D, target: Error) -> bool
    requires target != ok
{
    if err == target { return true }
    @walk_code(.has, D, D)
    return false
}

// Returns the first value of type T in d, in the order of the walk (d
// itself first, then the values inside it and inside its causes), or
// none.
//
// Pure.
pub find :: fn(d: $D, $T: type) -> ?T {
    @walk_code(.find, D, T)
    return none
}

// Returns the number of levels of an error with detail d: 1 and one for
// each cause whose error is not `ok`.
//
// Pure.
pub depth :: fn(d: $D) -> int {
    n := 1
    @walk_code(.count, D, D)
    return n
}

// Writes level i of err and its detail d to w, as `show_one` writes it,
// and returns that level's error: level 0 is err with d, level k the k-th
// cause of the walk. For structured logs, one level at a time.
//
// Errors: the writer's (write_err).
pub show_level :: fn(w: *Writer, err: Error, d: $D, i: int) -> (level: Error, write_err: Error)
    requires 0 <= i && i < depth(d)
{
    if i == 0 { return err, show_one(w, err, d) }
    n := 0
    @walk_code(.level, D, D)
    return ok, ok
}

// Several errors with details of type D, kept in the caller's storage:
// the first `n` of `items` are recorded, and `dropped` counts those that
// did not fit.
pub List :: fn($D: type) -> type {
    return struct {
        pub items:   []Cause(D)     // the caller's storage
        pub n:       int            // the number recorded
        pub dropped: int            // the number that did not fit
    }
}

// Returns an empty list that records into buf.
//
// buf must outlive the list.
pub list :: fn(buf: []Cause($D)) -> List(D)
    requires len(buf) > 0
{
    return List(D).{ items = buf }
}

// Records err with its detail d in l, or counts it in l.dropped when l
// is full.
pub add :: fn(l: *List($D), err: Error, d: D)
    requires err != ok
{
    if l.n < len(l.items) {
        l.items[l.n] = Cause(D).{ err = err, d = d }
        l.n += 1
    } else {
        l.dropped += 1
    }
}

// Returns the first error recorded in l, or ok if l is empty.
//
// Pure.
pub first :: fn(l: *List($D)) -> Error {
    if l.n == 0 { return ok }
    return l.items[0].err
}

// Writes the errors recorded in l to w, each as `show` writes it, on
// lines of their own, then `and N more` when N errors were dropped. No
// newline is written after the last line.
//
// Errors: the writer's.
pub show_list :: fn(w: *Writer, l: *List($D)) -> Error {
    e: Error = ok
    for i in 0..l.n {
        if i > 0 && e == ok { e = io.write_str(w, "\n") }
        if e == ok { e = show(w, l.items[i].err, l.items[i].d) }
    }
    if l.dropped > 0 && e == ok { e = fmt.print(w, "\nand % more", l.dropped) }
    return e
}

// ---- the error trace (spec §10.4) ------------------------------------------------------
//
// Each thread of execution keeps the last 32 records of the errors its
// functions returned. A handler (an `else` block on a call, or an `if` or
// `switch` block that tests the error right after its call) holds the
// record of the error it handles; `trace` returns that record's trace,
// newest first: the `return`s it went through, down to where it was
// created.
//
// ```
//     main.load        cfg.w:31:9           std/core.NotFound
//     main.read_conf   cfg.w:12:5
//     std/fs.open      std/fs/fs.w:88:5
//     std/core.Fs.open std/core/core.w:109:9   (origin)
// ```

// The kind of an entry: where an error was created (`origin`), created
// while another was being handled (`during`: the entries after it are the
// handled error's), passed up (`propagate`), or ended a task (`spawn`).
pub Kind :: enum { origin; during; propagate; spawn }

// One entry of a trace: its kind, the error, the location of its `return`
// (of the capability member, for an error of the runtime; empty for
// `spawn`) and the display name of the function that contains it (of the
// member; of the task's entry function for `spawn`).
pub Entry :: struct { pub kind: Kind; pub code: Error; pub loc: diag.Loc; pub function: string }

// Returns the trace of the error being handled, newest first, in buf (at
// most len(buf) entries), and whether it is incomplete: its older records
// were lost (only the last 32 are kept), or it did not fit in buf. With no
// error being handled it returns no entries and false.
pub trace :: fn(buf: []Entry) -> (entries: []Entry, incomplete: bool) {
    b := value.trace_block()
    if b == 0 { return buf[..0], false }
    held := ld32(b, 260)
    if held == 0 { return buf[..0], false }
    n := ld32(b, 256)
    lo := ld32(b, 264)
    k := held - 1
    if k < lo || k >= n { return buf[..0], true }
    i := 0
    while true {
        if i == len(buf) { return buf[..i], true }
        at := cast(uint, 8 * (k % 32))
        sk := cast(u32, ld32(b, at))
        kind := Kind.propagate
        switch sk & 3 {
        case 0: kind = .origin
        case 1: kind = .during
        case 3: kind = .spawn
        else:
        }
        code: Error = ok
        unsafe { code = raw.load(Error, cast(rawptr, b + at + 4)) }
        site := sk >> 9
        e := Entry.{ kind = kind, code = code, function = value.trace_site(site, 1) }
        if kind != .spawn { e.loc = parse_loc(value.trace_site(site, 0)) }
        buf[i] = e
        i += 1
        if kind == .origin { return buf[..i], false }
        if sk & 4 != 0 { return buf[..i], true }
        k -= 1
        if k < 0 || k < lo { return buf[..i], true }
    }
    return buf[..i], true
}

ld32 :: fn(b: uint, off: uint) -> int {
    unsafe { return cast(int, raw.load(u32, cast(rawptr, b + off))) }
}

// FILE:LINE:COL as a location.
parse_loc :: fn(s: string) -> diag.Loc {
    c2 := len(s) - 1
    while c2 >= 0 && s[c2] != ':' { c2 -= 1 }
    c1 := c2 - 1
    while c1 >= 0 && s[c1] != ':' { c1 -= 1 }
    if c1 < 0 { return diag.Loc.{ file = s } }
    return diag.Loc.{ file = s[..c1], line = digits(s[c1 + 1..c2]), col = digits(s[c2 + 1..]) }
}

digits :: fn(s: string) -> int {
    v := 0
    for i in 0..len(s) {
        if s[i] >= '0' && s[i] <= '9' { v = v * 10 + cast(int, s[i] - '0') }
    }
    return v
}

// Writes the trace of the error being handled (`trace`), one entry per
// line, each beginning with four spaces: the function, the location, the
// error where it changes, `(origin)` at the origin; `while handling:`
// after a `during` entry; `… earlier entries lost` when it is incomplete.
// With no error being handled it writes nothing.
//
// Errors: the writer's.
pub write_trace :: fn(w: *Writer) -> Error {
    buf: [32]Entry
    es, inc := trace(buf[..])
    o := fmt.out(w)
    last: Error = ok
    for i in 0..len(es) {
        x := es[i]
        if x.kind == .spawn {
            fmt.put(&o, "    task %", x.function)
        } else {
            fmt.put(&o, "    %  %:%:%", x.function, x.loc.file, x.loc.line, x.loc.col)
        }
        if i == 0 || x.code != last { fmt.put(&o, "  %", error_name(x.code)) }
        last = x.code
        if x.kind == .origin { fmt.put(&o, "  (origin)") }
        fmt.put(&o, "\n")
        if x.kind == .during && i + 1 < len(es) { fmt.put(&o, "    while handling:\n") }
    }
    if inc { fmt.put(&o, "    … earlier entries lost\n") }
    return fmt.out_error(&o)
}

// ---- the walk, generated per detail type ----------------------------------------------

// The names the generated code uses: the parameters and locals of the
// function whose body invokes the generator.
Names :: struct {
    d:      code    // the detail parameter
    w:      code    // the writer
    target: code    // is: the error looked for
    n:      code    // depth, show_level: the level counter
    i:      code    // show_level: the level asked for
    e:      code    // show: the write error
}

names :: fn() -> Names {
    return Names.{ d = ast.ident("d"), w = ast.ident("w"), target = ast.ident("target"),
        n = ast.ident("n"), i = ast.ident("i"), e = ast.ident("e") }
}

// The statements of walk `k` over the parameter d of type t (find: for
// values of type want), or a failure if a level of t has several causes.
walk_code :: fn(k: Walk, t: type, want: type) -> (code, Error(ast.Failure)) {
    s, _, why := walk(k, names(), t, want, names().d)
    if why != "" { return ast.absent(), BadDetail, ast.Failure.{ note = why } }
    return s, ok
}

// Is t an instance of `Cause`?
is_cause :: fn(t: type) -> bool {
    return ast.type_tag(t, CauseMark) != none
}

// The statements of walk k over x of type t; the number of causes in x's
// level (a union counts its variant with the most); why, when a level has
// more than one.
walk :: fn(k: Walk, nm: Names, t: type, want: type, x: code) -> (code, int, string) {
    if is_cause(t) {
        inner := ast.list()
        if k == .find && t == want {
            inner = #quote { return $(x) }
        } else {
            s, _, why := walk(k, nm, field_info(t, 1).type, want, #quote($(x).d))
            if why != "" { return s, 1, why }
            inner = ast.concat(at_cause(k, nm, x), s)
        }
        return #quote { if $(x).err != ok { $(..inner) } }, 1, ""
    }
    if k == .find && t == want { return #quote { return $(x) }, 0, "" }
    switch type_info(t) {
    case .record(n):
        out := ast.list()
        causes := 0
        for i in 0..n {
            f := field_info(t, i)
            if !f.is_pub {
                // std/errors cannot read it
                if holds_cause(f.type) { return out, 0, ast.join("the field ", f.name, " of ", type_name(t), " can hold an errors.Cause but is not pub") }
                continue
            }
            s, m, why := walk(k, nm, f.type, want, #quote($(x).$(f.name)))
            if why != "" { return out, m, why }
            out = ast.concat(out, s)
            causes += m
        }
        if causes > 1 { return out, causes, ast.join(type_name(t), " has more than one errors.Cause in one level (use errors.List for several errors)") }
        return out, causes, ""
    case .tagged(n):
        cases := ast.list()
        causes := 0
        for i in 0..n {
            v := variant_info(t, i)
            if !v.has_payload { continue }
            p := ast.fresh("p")
            s, m, why := walk(k, nm, v.payload, want, p)
            if why != "" { return cases, m, why }
            if m > causes { causes = m }
            if ast.count(s) > 0 { cases = ast.concat(cases, #quote { case .$(v.name)($(p)): $(..s) }) }
        }
        if ast.count(cases) == 0 { return cases, causes, "" }
        return #quote { switch $(x) { $(..cases) else: } }, causes, ""
    case .optional(e):
        p := ast.fresh("p")
        s, m, why := walk(k, nm, e, want, p)
        if ast.count(s) == 0 { return s, m, why }
        return #quote { if $(p) := $(x) { $(..s) } }, m, why
    case .array(ai):
        i := ast.fresh("i")
        s, m, why := walk(k, nm, ai.elem, want, #quote($(x)[$(i)]))
        if why == "" && m > 0 && ai.len > 1 {
            why = ast.join(type_name(t), " holds several errors.Cause in one level (use errors.List for several errors)")
        }
        if ast.count(s) == 0 || ai.len == 0 { return ast.list(), m, why }
        return #quote { for $(i) in 0..$(ast.int_lit(cast(u64, ai.len))) { $(..s) } }, m, why
    else:
        return ast.list(), 0, ""
    }
}

// Can a value of type t hold a cause?
holds_cause :: fn(t: type) -> bool {
    if is_cause(t) { return true }
    switch type_info(t) {
    case .record(n):
        for i in 0..n {
            if holds_cause(field_info(t, i).type) { return true }
        }
        return false
    case .tagged(n):
        for i in 0..n {
            if holds_cause(variant_info(t, i).payload) { return true }
        }
        return false
    case .optional(e): return holds_cause(e)
    case .array(ai): return holds_cause(ai.elem)
    else: return false
    }
}

// The statements of walk k at the cause x, before its detail is walked.
at_cause :: fn(k: Walk, nm: Names, x: code) -> code {
    switch k {
    case .has:
        return #quote { if $(x).err == $(nm.target) { return true } }
    case .find:
        return ast.list()
    case .count:
        return #quote { $(nm.n) += 1 }
    case .level:
        return #quote {
            $(nm.n) += 1
            if $(nm.n) == $(nm.i) { return $(x).err, show_one($(nm.w), $(x).err, $(x).d) }
        }
    case .show:
        return #quote {
            if $(nm.e) == ok { $(nm.e) = $(nm.w).write_str($(nm.w).data, "\n  caused by: ") }
            if $(nm.e) == ok { $(nm.e) = show_one($(nm.w), $(x).err, $(x).d) }
        }
    }
}

// ---- the fallback form of a level ------------------------------------------------------

// The statements that end `show_one` for a detail type t without a
// formatter: the message, then the fields unless there are none.
fallback :: fn(t: type) -> code {
    w := ast.ident("w")
    e := ast.fresh("e")
    out := #quote { $(e) := $(w).write_str($(w).data, error_message($(ast.ident("err")))) }
    if shows_fields(t) {
        out = ast.concat(out, put(e, w, " "))
        out = ast.concat(out, fields(t, ast.ident("d"), e, w, false))
    }
    return ast.concat(out, #quote { return $(e) })
}

// Does the fallback write the value of a detail of type t: not for an
// empty struct, nor for one whose fields are all causes.
shows_fields :: fn(t: type) -> bool {
    switch type_info(t) {
    case .record(n):
        for i in 0..n {
            f := field_info(t, i)
            if f.is_pub && !only_cause(f.type) { return true }
        }
        return false
    else:
        return !only_cause(t)
    }
}

// Is t a cause, or an optional or array of causes (left out of the
// fallback form)?
only_cause :: fn(t: type) -> bool {
    if is_cause(t) { return true }
    switch type_info(t) {
    case .optional(e): return only_cause(e)
    case .array(ai): return only_cause(ai.elem)
    else: return false
    }
}

// The statements that write x of type t in the fallback form: a struct as
// `.{name = value, …}`, a union as `.variant` or `.variant(payload)`, an
// optional as `none` or its payload, an array as `[a, b]`, causes left
// out, the other values as `fmt.write_any` writes them; nested, a part of
// an aggregate, writes a string or rune quoted and an enum as `.name`, as
// `fmt.write_any` writes the parts of its aggregates.
fields :: fn(t: type, x: code, e: code, w: code, nested: bool) -> code {
    switch type_info(t) {
    case .record(n):
        out := put(e, w, ".{")
        sep := ""
        for i in 0..n {
            f := field_info(t, i)
            if !f.is_pub || only_cause(f.type) { continue }
            out = ast.concat(out, put(e, w, ast.join(sep, f.name, " = ")))
            out = ast.concat(out, fields(f.type, #quote($(x).$(f.name)), e, w, true))
            sep = ", "
        }
        return ast.concat(out, put(e, w, "}"))
    case .tagged(n):
        cases := ast.list()
        for i in 0..n {
            v := variant_info(t, i)
            if !v.has_payload {
                cases = ast.concat(cases, #quote { case .$(v.name): $(..put(e, w, ast.join(".", v.name))) })
            } else if only_cause(v.payload) {
                cases = ast.concat(cases, #quote { case .$(v.name)(_): $(..put(e, w, ast.join(".", v.name))) })
            } else {
                p := ast.fresh("p")
                body := put(e, w, ast.join(".", v.name, "("))
                body = ast.concat(body, fields(v.payload, p, e, w, true))
                body = ast.concat(body, put(e, w, ")"))
                cases = ast.concat(cases, #quote { case .$(v.name)($(p)): $(..body) })
            }
        }
        return #quote { switch $(x) { $(..cases) } }
    case .optional(o):
        p := ast.fresh("p")
        return #quote { if $(p) := $(x) { $(..fields(o, p, e, w, nested)) } else { $(..put(e, w, "none")) } }
    case .array(ai):
        i := ast.fresh("i")
        out := ast.concat(put(e, w, "["), #quote {
            for $(i) in 0..$(ast.int_lit(cast(u64, ai.len))) {
                if $(i) > 0 { $(..put(e, w, ", ")) }
                $(..fields(ai.elem, #quote($(x)[$(i)]), e, w, true))
            }
        })
        return ast.concat(out, put(e, w, "]"))
    case .string:
        if nested { return #quote { if $(e) == ok { $(e) = value.write_quoted($(w), $(x), '"') } } }
    case .rune:
        if nested { return #quote { if $(e) == ok { $(e) = value.write_rune_quoted($(w), $(x)) } } }
    case .enumeration:
        if nested { return ast.concat(put(e, w, "."), any_of(x, e, w)) }
    case .distinct_type(b):
        if nested && quoted_kind(b) { return fields(b, #quote(cast($(b), $(x))), e, w, true) }
    else:
    }
    return any_of(x, e, w)
}

// The statement that writes x as `fmt.write_any` writes it.
any_of :: fn(x: code, e: code, w: code) -> code {
    return #quote { if $(e) == ok { $(e) = fmt.print($(w), "%", $(x)) } }
}

// Whether a part of type t is written differently inside an aggregate: a
// string, rune or enum, or a distinct type of one.
quoted_kind :: fn(t: type) -> bool {
    switch type_info(t) {
    case .string, .rune, .enumeration: return true
    case .distinct_type(b): return quoted_kind(b)
    else: return false
    }
}

// The statement that writes s to w unless e is already an error.
put :: fn(e: code, w: code, s: string) -> code {
    return #quote { if $(e) == ok { $(e) = $(w).write_str($(w).data, $(s)) } }
}
