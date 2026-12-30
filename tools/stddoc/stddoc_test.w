// The tests of the scanner (`w1 test tools/stddoc`, run by make
// std-docs-fresh).

SOURCE :: `// std/x: a module.
//
// More about it.
a :: import "std/a"

// Adds one.
//   indented
//no space
pub inc :: fn(x: int) -> int { return x + 1 }

// Not a doc comment: a blank line follows.

pub bare :: 3

// Grows s.
pub grow :: fn(s: []int, n: int) -> []int
    requires n >= len(s)
    requires s == T.{}  // a literal brace is no body
{
    return s
}

// A point.
#tag json.name("pt")
pub Point :: struct {
    // The x.
    pub x: f64
    hidden: int
    // A comment of a hidden field.
    other: int
    pub y: f64      // the y
}
pub Pair :: struct { pub a: int; b: int }
pub Opaque :: struct { a: int; b: string }
pub Empty :: struct {}
pub S :: "{ not a brace"   // nor this {
// Last.
pub last :: unsafe fn() -> struct { x: int } { return .{} }
test "example: x.inc" (sys: *System) {
    y := inc(1)
}
`

scan :: fn(a: *Allocator) -> []Item {
    ls, err := scan_lines(a, SOURCE)
    assert(err == ok)
    items, err2 := scan_items(a, list.items(&ls))
    assert(err2 == ok)
    return list.items(&items)
}

test "lines, depths and raw strings" (sys: *System) {
    ar := mem.arena(sys.alloc, 1 << 16)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)
    ls, err := scan_lines(&a, "f :: fn() {\n    s := \"}\"\n    r := `\n}`\n}\nx :: 1")
    assert(err == ok && list.count(&ls) == 6)
    l := list.items(&ls)
    assert(l[1].depth == 1 && l[2].depth == 1 && l[3].raw && l[3].depth == 1)
    assert(l[4].depth == 1 && l[5].depth == 0 && l[5].text == "x :: 1")
}

test "items and doc comments" (sys: *System) {
    ar := mem.arena(sys.alloc, 1 << 16)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)
    items := scan(&a)
    assert(len(items) == 11)
    assert(items[0].kind == .other && items[1].name == "inc")
    assert(items[1].doc == "Adds one.\n  indented\nno space")
    assert(items[1].head == "pub inc :: fn(x: int) -> int")
    assert(items[2].name == "bare" && items[2].doc == "" && items[2].head == "pub bare :: 3")
    assert(items[3].head == "pub grow :: fn(s: []int, n: int) -> []int\n    requires n >= len(s)\n    requires s == T.{}  // a literal brace is no body")
    assert(items[4].name == "Point" && items[4].doc == "A point.")
    assert(items[4].head == "pub Point :: struct {\n    // The x.\n    pub x: f64\n    pub y: f64      // the y\n    // … internal fields\n}")
    assert(items[5].head == "pub Pair :: struct { pub a: int; … }")
    assert(items[6].head == "pub Opaque :: struct { … }")
    assert(items[7].head == "pub Empty :: struct {}")
    assert(items[8].head == "pub S :: \"{ not a brace\"   // nor this {")
    assert(items[9].head == "pub last :: unsafe fn() -> struct { x: int }" && items[9].doc == "Last.")
    assert(items[10].kind == .test_decl && items[10].name == "example: x.inc")
    assert(items[10].first == 38 && items[10].last == 40 && items[9].first == 37)
}

test "the module doc" (sys: *System) {
    ar := mem.arena(sys.alloc, 1 << 16)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)
    ls, err := scan_lines(&a, SOURCE)
    assert(err == ok)
    doc, err2 := file_doc(&a, list.items(&ls))
    assert(err2 == ok && doc == "std/x: a module.\n\nMore about it.")
    s1 := summary(&a, "a module (spec §1.2). More.")
    s2 := summary(&a, "two\nlines")
    assert(s1 == "a module" && s2 == "two lines")
}

test "anchors and pages" (sys: *System) {
    ar := mem.arena(sys.alloc, 1 << 16)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)
    an := anchor(&a, "`NotFound`, `IsDirectory`")
    assert(an == "notfound-isdirectory")
    assert(anchor_base("builder-1") == "builder" && anchor_base("a-b") == "a-b")
    p, err := page_name(&a, "compress/flate")
    assert(err == ok && p == "compress-flate.md")
}
