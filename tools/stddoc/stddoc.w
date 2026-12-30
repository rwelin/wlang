// tools/stddoc: the std reference generator (std/STYLE.md §11).
//
//   w1 run tools/stddoc STD OUT
//
// writes OUT/README.md (the index) and OUT/<module>.md for every public
// module of the library in STD: the module doc, and for each pub
// declaration its head (a function's signature and contracts, a struct's
// pub fields, a constant whole), its doc comment (spec lex.comment.doc)
// and its examples. A test named "example: m.decl" is shown under
// m.decl, and "example: m" under the module doc. Consecutive declarations
// with no doc comment of their own are shown under the doc of the one
// above them. std/rt is internal and has no page.
//
// It fails (status 1, after writing every page) if a pub declaration has
// no doc comment, a module doc does not start with "std/<module>: ", or
// an example names no declaration. `make std-docs` runs it into docs/std,
// `make std-docs-fresh` checks that docs/std is what it writes.
fmt  :: import "std/fmt"
fs   :: import "std/fs"
io   :: import "std/io"
list :: import "std/list"
mem  :: import "std/mem"
str  :: import "std/str"

// The module (relative to STD) that is internal: no page, and not scanned.
INTERNAL :: "rt"
// The directory of a module's examples: a module of tests that imports it.
EXAMPLES :: "examples"

// What a file contributes: the module doc and declarations, declarations,
// or examples.
FileRole :: enum { main_file; part; examples }

// The output of one module.
Module :: struct {
    path:    string                 // "str", "compress/flate"
    leaf:    string                 // the import name: "str", "flate"
    doc:     string                 // the module doc without "std/<path>: "
    example: string
    entries: list.List(Entry)
}

// One heading of a page: a pub declaration, and the declarations
// grouped under it.
Entry :: struct {
    names:   list.List(string)
    head:    string
    doc:     string
    example: string
    file:    string
    last:    int                    // the last line of its last declaration
    anchor:  string                 // of its heading on the page
}

Tool :: struct {
    a:        *Allocator
    fs:       *fs.Fs
    stderr:   *io.Writer
    problems: int
}

main :: fn(sys: *System) -> int {
    if len(sys.args) != 3 {
        _ = io.write_str(sys.stderr, "usage: stddoc STD OUT\n")
        return 2
    }
    ar := mem.arena(sys.alloc, 1 << 20)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)
    t := Tool.{ a = &a, fs = sys.fs, stderr = sys.stderr }
    mods := list.init(Module, &a)
    err := find_modules(&t, sys.args[1], "", &mods)
    if err == ok {
        for i in 0..list.count(&mods) {
            err = load_module(&t, sys.args[1], &list.items(&mods)[i])
            if err != ok { break }
        }
    }
    if err == ok {
        for i in 0..list.count(&mods) {
            err = write_page(&t, sys.args[2], &list.items(&mods)[i])
            if err != ok { break }
        }
    }
    if err == ok { err = write_index(&t, sys.args[2], list.items(&mods)) }
    if err != ok {
        _ = fmt.print(sys.stderr, "stddoc: %\n", error_message(err))
        return 1
    }
    if t.problems > 0 { return 1 }
    return 0
}

// Reports a problem with the sources.
problem :: fn(t: *Tool, file: string, line: int, msg: string) {
    _ = fmt.print(t.stderr, "%:%: %\n", file, line, msg)
    t.problems += 1
}

// --- finding the modules ------------------------------------------------

// Appends the modules in root/rel and below it to out, sorted by path.
find_modules :: fn(t: *Tool, root: string, rel: string, out: *list.List(Module)) -> Error {
    dir, err := join(t.a, root, rel)
    if err != ok { return err }
    names, err2 := sorted_dir(t, dir)
    if err2 != ok { return err2 }
    for name in names {
        if str.find(name, ".") != none { continue }
        sub, err3 := join(t.a, rel, name)
        if err3 != ok { return err3 }
        if sub == INTERNAL || name == EXAMPLES { continue }
        path, err4 := join(t.a, root, sub)
        if err4 != ok { return err4 }
        files, lerr := fs.list_dir(t.fs, t.a, path)
        if lerr == fs.NotDirectory { continue }
        if lerr != ok { return lerr }
        if has_w_file(files) {
            m := Module.{ path = sub, leaf = name, entries = list.init(Entry, t.a) }
            err = list.push(out, m)
            if err != ok { return err }
        }
        err = find_modules(t, root, sub, out)
        if err != ok { return err }
    }
    return ok
}

has_w_file :: fn(names: []string) -> bool {
    for n in names {
        if ends_with(n, ".w") { return true }
    }
    return false
}

// The entries of dir, sorted (spec leaves list_dir's order open).
sorted_dir :: fn(t: *Tool, dir: string) -> ([]string, Error) {
    names, err := fs.list_dir(t.fs, t.a, dir)
    if err != ok { return _, err }
    for i in 1..len(names) {
        k := i
        while k > 0 && str.compare(names[k - 1], names[k]) > 0 {
            x := names[k]
            names[k] = names[k - 1]
            names[k - 1] = x
            k -= 1
        }
    }
    return names, ok
}

// --- reading a module ---------------------------------------------------

load_module :: fn(t: *Tool, root: string, m: *Module) -> Error {
    dir, err := join(t.a, root, m.path)
    if err != ok { return err }
    names, err2 := sorted_dir(t, dir)
    if err2 != ok { return err2 }
    main_file, err3 := concat(t.a, m.leaf, ".w")
    if err3 != ok { return err3 }
    // the main file first: it holds the module doc
    found := false
    for name in names {
        if name == main_file {
            found = true
            err = load_file(t, dir, m.path, name, m, .main_file)
            if err != ok { return err }
        }
    }
    rel, err4 := join(t.a, m.path, main_file)
    if err4 != ok { return err4 }
    if !found { problem(t, rel, 1, "a module needs a file named after it, with the module doc") }
    for name in names {
        if ends_with(name, ".w") && name != main_file {
            err = load_file(t, dir, m.path, name, m, .part)
            if err != ok { return err }
        }
    }
    edir, err5 := join(t.a, dir, EXAMPLES)
    if err5 != ok { return err5 }
    erel, err6 := join(t.a, m.path, EXAMPLES)
    if err6 != ok { return err6 }
    enames, lerr := fs.list_dir(t.fs, t.a, edir)
    if lerr == fs.NotFound { return ok }
    if lerr != ok { return lerr }
    for name in enames {
        if ends_with(name, ".w") {
            err = load_file(t, edir, erel, name, m, .examples)
            if err != ok { return err }
        }
    }
    return ok
}

// Reads the file dir/name (reldir/name in messages) of m's sources.
load_file :: fn(t: *Tool, dir: string, reldir: string, name: string, m: *Module, role: FileRole) -> Error {
    path, err := join(t.a, dir, name)
    if err != ok { return err }
    rel, err2 := join(t.a, reldir, name)
    if err2 != ok { return err2 }
    bytes, ferr, fd := fs.read_all(t.fs, t.a, path)
    if ferr != ok {
        _ = fs.show(t.stderr, ferr, fd)
        _ = io.write_str(t.stderr, "\n")
        return ferr
    }
    text, err3 := str.from_bytes(t.a, bytes)
    if err3 != ok { return err3 }
    ls, err4 := scan_lines(t.a, text)
    if err4 != ok { return err4 }
    lines := list.items(&ls)
    if role == .main_file {
        doc, err5 := file_doc(t.a, lines)
        if err5 != ok { return err5 }
        prefix, err6 := concat(t.a, "std/", m.path)
        if err6 == ok { prefix, err6 = concat(t.a, prefix, ": ") }
        if err6 != ok { return err6 }
        if str.starts_with(doc, prefix) {
            m.doc = doc[len(prefix)..]
        } else {
            msg, err7 := concat(t.a, "the module doc does not start with ", prefix)
            if err7 != ok { return err7 }
            problem(t, rel, 1, msg)
        }
    }
    items, err8 := scan_items(t.a, lines)
    if err8 != ok { return err8 }
    from := -1                  // examples: where the declarations before the next test start
    for it in list.items(&items) {
        if role != .examples {
            if it.kind == .pub_decl && !ends_with(name, "_test.w") { err = add_decl(t, m, rel, it) }
        } else if it.kind == .test_decl {
            setup := ""
            if from >= 0 { setup, err = example_body(t.a, lines[from..it.first], 0) }
            if err == ok { err = add_example(t, m, rel, setup, lines, it) }
            from = -1
        } else if from < 0 && str.find(lines[it.first].text, ":: import \"") == none {
            from = doc_top(lines, it.first)
        }
        if err != ok { return err }
    }
    return ok
}

// Adds a pub declaration to m: a new entry, or the last entry if the
// declaration has no doc and directly follows it.
add_decl :: fn(t: *Tool, m: *Module, file: string, it: Item) -> Error {
    n := list.count(&m.entries)
    if it.doc == "" && n > 0 {
        e := &list.items(&m.entries)[n - 1]
        if e.file == file && e.last + 1 == it.first {
            err := list.push(&e.names, it.name)
            if err != ok { return err }
            head, err2 := concat(t.a, e.head, "\n")
            if err2 == ok { head, err2 = concat(t.a, head, it.head) }
            if err2 != ok { return err2 }
            e.head = head
            e.last = it.last
            return ok
        }
    }
    if it.doc == "" {
        msg, err := concat(t.a, it.name, " is pub and has no doc comment")
        if err != ok { return err }
        problem(t, file, it.first + 1, msg)
    }
    e := Entry.{ names = list.init(string, t.a), head = it.head, doc = it.doc, file = file, last = it.last }
    err := list.push(&e.names, it.name)
    if err != ok { return err }
    return list.push(&m.entries, e)
}

// Attaches the example test it to the declaration it names.
// The example is the test's body, after setup: the declarations between
// the test and the one before it.
add_example :: fn(t: *Tool, m: *Module, file: string, setup: string, ls: []Line, it: Item) -> Error {
    if !str.starts_with(it.name, "example: ") {
        problem(t, file, it.first + 1, "an example's name must start with \"example: \"")
        return ok
    }
    target := it.name[len("example: ")..]
    body, err := example_body(t.a, ls[it.first + 1..it.last], 4)
    if err == ok && setup != "" {
        body, err = concat(t.a, "\n\n", body)
        if err == ok { body, err = concat(t.a, setup, body) }
    }
    if err != ok { return err }
    if target == m.leaf {
        m.example, err = append_example(t.a, m.example, body)
        return err
    }
    for i in 0..list.count(&m.entries) {
        e := &list.items(&m.entries)[i]
        for name in list.items(&e.names) {
            full, err2 := concat(t.a, m.leaf, ".")
            if err2 == ok { full, err2 = concat(t.a, full, name) }
            if err2 != ok { return err2 }
            if full == target {
                e.example, err = append_example(t.a, e.example, body)
                return err
            }
        }
    }
    msg, err3 := concat(t.a, "the example names no pub declaration of this module: ", target)
    if err3 != ok { return err3 }
    problem(t, file, it.first + 1, msg)
    return ok
}

append_example :: fn(a: *Allocator, old: string, body: string) -> (string, Error) {
    if old == "" { return body, ok }
    s, err := concat(a, old, "\n\n")
    if err != ok { return _, err }
    return concat(a, s, body)
}

// The lines ls without up to indent leading spaces each, and without
// trailing blank lines.
example_body :: fn(a: *Allocator, ls: []Line, indent: int) -> (string, Error) {
    n := len(ls)
    while n > 0 && is_blank(ls[n - 1].text) { n -= 1 }
    b := str.builder(a)
    for i in 0..n {
        s := ls[i].text
        k := 0
        while k < indent && k < len(s) && s[k] == ' ' { k += 1 }
        if i > 0 {
            err := str.append(&b, "\n")
            if err != ok { return _, err }
        }
        err := str.append(&b, s[k..])
        if err != ok { return _, err }
    }
    return str.finish(&b), ok
}

// --- writing the reference ----------------------------------------------

// The page of a module: its path with "/" replaced by "-", and ".md".
page_name :: fn(a: *Allocator, path: string) -> (string, Error) {
    b := str.builder(a)
    for i in 0..len(path) {
        c := path[i]
        if c == '/' { c = '-' }
        err := str.append_rune(&b, cast(rune, c))
        if err != ok { return _, err }
    }
    err := str.append(&b, ".md")
    if err != ok { return _, err }
    return str.finish(&b), ok
}

write_page :: fn(t: *Tool, out: string, m: *Module) -> Error {
    b := str.builder(t.a)
    err := fmt.append(&b, "# std/%\n\n", m.path)
    if err == ok { err = paragraph(&b, capitalised(t.a, m.doc)) }
    if err == ok && m.example != "" { err = code_block(&b, m.example) }
    if err == ok { err = set_anchors(t, m) }
    if err == ok && list.count(&m.entries) > 0 { err = contents(&b, m) }
    for i in 0..list.count(&m.entries) {
        if err != ok { break }
        err = entry(t, &b, &list.items(&m.entries)[i])
    }
    if err != ok { return err }
    name, err2 := page_name(t.a, m.path)
    if err2 != ok { return err2 }
    return write_file(t, out, name, str.finish(&b))
}

// Gives each entry the anchor GitHub gives its heading: the second
// heading with the same anchor gets "-1" appended, and so on.
set_anchors :: fn(t: *Tool, m: *Module) -> Error {
    es := list.items(&m.entries)
    for i in 0..len(es) {
        heading, err := heading_of(t.a, &es[i])
        if err != ok { return err }
        base := anchor(t.a, heading)
        same := 0
        for k in 0..i {
            if anchor_base(es[k].anchor) == base { same += 1 }
        }
        es[i].anchor = base
        if same > 0 {
            b := str.builder(t.a)
            err = fmt.append(&b, "%-%", base, same)
            if err != ok { return err }
            es[i].anchor = str.finish(&b)
        }
    }
    return ok
}

// An anchor without the "-N" set_anchors appends.
anchor_base :: fn(s: string) -> string {
    k := len(s)
    while k > 0 && s[k - 1] >= '0' && s[k - 1] <= '9' { k -= 1 }
    if k > 0 && k < len(s) && s[k - 1] == '-' { return s[..k - 1] }
    return s
}

// One line linking to every entry.
contents :: fn(b: *str.Builder, m: *Module) -> Error {
    err := str.append(b, "Declarations:")
    sep := " "
    for i in 0..list.count(&m.entries) {
        e := &list.items(&m.entries)[i]
        for name in list.items(&e.names) {
            if err == ok { err = fmt.append(b, "%[`%`](#%)", sep, name, e.anchor) }
            sep = " · "
        }
    }
    if err == ok { err = str.append(b, "\n\n") }
    return err
}

// The heading of an entry: its names, in backquotes.
heading_of :: fn(a: *Allocator, e: *Entry) -> (string, Error) {
    b := str.builder(a)
    err := ok
    for i in 0..list.count(&e.names) {
        if i > 0 && err == ok { err = str.append(&b, ", ") }
        if err == ok { err = fmt.append(&b, "`%`", list.get(&e.names, i)) }
    }
    if err != ok { return _, err }
    return str.finish(&b), ok
}

// The anchor GitHub gives a heading: lowercase letters, digits, "_" and
// "-", spaces as "-", everything else dropped.
anchor :: fn(a: *Allocator, heading: string) -> string {
    b := str.builder(a)
    for i in 0..len(heading) {
        c := heading[i]
        if c >= 'A' && c <= 'Z' { c += 32 }
        if c == ' ' { c = '-' }
        if is_ident(c) || c == '-' { _ = str.append_rune(&b, cast(rune, c)) }
    }
    return str.finish(&b)
}

entry :: fn(t: *Tool, b: *str.Builder, e: *Entry) -> Error {
    heading, err := heading_of(t.a, e)
    if err != ok { return err }
    err = fmt.append(b, "## %\n\n", heading)
    if err == ok { err = code_block(b, e.head) }
    if err == ok { err = paragraph(b, e.doc) }
    if err == ok && e.example != "" {
        err = str.append(b, "Example:\n\n")
        if err == ok { err = code_block(b, e.example) }
    }
    return err
}

paragraph :: fn(b: *str.Builder, text: string) -> Error {
    if text == "" { return ok }
    return fmt.append(b, "%\n\n", text)
}

code_block :: fn(b: *str.Builder, code: string) -> Error {
    return fmt.append(b, "```w\n%\n```\n\n", code)
}

// s with its first letter in upper case.
capitalised :: fn(a: *Allocator, s: string) -> string {
    if len(s) == 0 || s[0] < 'a' || s[0] > 'z' { return s }
    b := str.builder(a)
    err := str.append_rune(&b, cast(rune, s[0] - 32))
    if err == ok { err = str.append(&b, s[1..]) }
    if err != ok { return s }
    return str.finish(&b)
}

// The first sentence of a module doc, on one line.
summary :: fn(a: *Allocator, doc: string) -> string {
    end := len(doc)
    for i in 0..len(doc) {
        if doc[i] == '.' && (i + 1 == len(doc) || doc[i + 1] == ' ' || doc[i + 1] == '\n') {
            end = i
            break
        }
    }
    s := doc[..end]
    // without "(spec …)" references
    if at := str.find(s, " (spec ") {
        if close := str.find(s[at..], ")") { s = without(a, s, at, at + close + 1) }
    }
    b := str.builder(a)
    while true {
        nl := str.find(s, "\n")
        if nl == none { break }
        _ = str.append(&b, s[..unwrap(nl)])
        _ = str.append(&b, " ")
        s = s[unwrap(nl) + 1..]
    }
    _ = str.append(&b, s)
    return str.finish(&b)
}

write_index :: fn(t: *Tool, out: string, mods: []Module) -> Error {
    b := str.builder(t.a)
    err := ok
    for line in INDEX_HEAD {
        if err == ok { err = fmt.append(&b, "%\n", line) }
    }
    for m in mods {
        if err != ok { break }
        page, err2 := page_name(t.a, m.path)
        if err2 != ok { return err2 }
        err = fmt.append(&b, "| [`std/%`](%) | % |\n", m.path, page, summary(t.a, m.doc))
    }
    if err != ok { return err }
    return write_file(t, out, "README.md", str.finish(&b))
}

INDEX_HEAD :: [15]string.{
    "# The W standard library",
    "",
    "This is the reference of the standard library, generated from the doc",
    "comments in `std/` by `tools/stddoc` (`make std-docs`; do not edit these",
    "files). The modules of spec §18 are Tier 0: their APIs are normative",
    "there, and these pages document the same declarations. The conventions",
    "every module follows are in [std/STYLE.md](../../std/STYLE.md).",
    "",
    "Each page shows a module's `pub` declarations in source order: a",
    "function's signature with its contracts, a struct's `pub` fields (`…`",
    "stands for internal ones), the doc comment, and the examples: the",
    "module's tests named \"example: …\", run by `make std-test`, in which",
    "`sys` is the test's `*System`.",
    "",
    "| module | |\n|---|---|",
}

write_file :: fn(t: *Tool, dir: string, name: string, text: string) -> Error {
    path, err := join(t.a, dir, name)
    if err != ok { return err }
    bytes, err2 := str.to_bytes(t.a, text)
    if err2 != ok { return err2 }
    werr, d := fs.write_all(t.fs, path, bytes)
    if werr != ok {
        _ = fs.show(t.stderr, werr, d)
        _ = io.write_str(t.stderr, "\n")
    }
    return werr
}

// s without the bytes from i to j.
without :: fn(a: *Allocator, s: string, i: int, j: int) -> string {
    r, err := concat(a, s[..i], s[j..])
    if err != ok { return s }
    return r
}

// --- strings --------------------------------------------------------------

ends_with :: fn(s: string, suffix: string) -> bool {
    return len(s) >= len(suffix) && s[len(s) - len(suffix)..] == suffix
}

// dir/name, or name if dir is "".
join :: fn(a: *Allocator, dir: string, name: string) -> (string, Error) {
    if dir == "" { return name, ok }
    s, err := concat(a, dir, "/")
    if err != ok { return _, err }
    return concat(a, s, name)
}
