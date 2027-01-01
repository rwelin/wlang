// scan.w: the source scanner. It splits a file into lines, knows the
// bracket depth at the start of each line (skipping comments and
// literals), and finds the module-scope items: their extent, their doc
// comment (spec lex.comment.doc) and, for `pub` declarations, the head
// that the reference shows.

// A line of a source file.
Line :: struct {
    text:  string       // without the LF
    depth: int          // ( [ { open at its start
    raw:   bool         // it starts inside a raw string
}

// A module-scope item: a declaration, an import or a test.
Item :: struct {
    first: int          // its first and last line (0-based)
    last:  int
    name:  string       // pub declarations: the name; tests: the test name; else ""
    kind:  ItemKind
    doc:   string       // the doc comment, "" if none
    head:  string       // pub declarations: the text the reference shows
}

ItemKind :: enum { other; pub_decl; test_decl }

// Splits text into lines and records the state at the start of each.
scan_lines :: fn(a: *Allocator, text: string) -> (list.List(Line), Error) {
    lines: list.List(Line) = list.init(a)
    n := len(text)
    depth := 0
    raw := false
    start := 0
    at := Line.{}
    i := 0
    while i < n {
        c := text[i]
        if c == '\n' {
            err := list.push(&lines, Line.{ text = text[start..i], depth = at.depth, raw = at.raw })
            if err != ok { return _, err }
            i += 1
            start = i
            at = Line.{ depth = depth, raw = raw }
            continue
        }
        if raw {
            if c == '`' { raw = false }
            i += 1
        } else if c == '`' {
            raw = true
            i += 1
        } else if c == '/' && i + 1 < n && text[i + 1] == '/' {
            while i < n && text[i] != '\n' { i += 1 }
        } else if c == '"' || c == '\'' {
            i = skip_quoted(text, i)
        } else {
            if c == '(' || c == '[' || c == '{' { depth += 1 }
            if c == ')' || c == ']' || c == '}' { depth -= 1 }
            i += 1
        }
    }
    if start < n {
        err := list.push(&lines, Line.{ text = text[start..], depth = at.depth, raw = at.raw })
        if err != ok { return _, err }
    }
    return lines, ok
}

// The index after the string or character literal that starts at i (or
// the LF that ends an unterminated one).
skip_quoted :: fn(text: string, i: int) -> int {
    q := text[i]
    k := i + 1
    while k < len(text) && text[k] != '\n' {
        if text[k] == '\\' {
            k += 2
            continue
        }
        if text[k] == q { return k + 1 }
        k += 1
    }
    return min(k, len(text))
}

is_space :: fn(c: u8) -> bool { return c == ' ' || c == '\t' }

// The line without its leading spaces and tabs.
trim_left :: fn(s: string) -> string {
    i := 0
    while i < len(s) && is_space(s[i]) { i += 1 }
    return s[i..]
}

trim_right :: fn(s: string) -> string {
    k := len(s)
    while k > 0 && (is_space(s[k - 1]) || s[k - 1] == '\n') { k -= 1 }
    return s[..k]
}

is_blank :: fn(s: string) -> bool { return len(trim_left(s)) == 0 }

// Does the line consist of optional spaces and a comment?
is_comment :: fn(s: string) -> bool { return str.starts_with(trim_left(s), "//") }

// Does line k start a module-scope item? (A #tag line belongs to the
// item below it.)
starts_item :: fn(ls: []Line, k: int) -> bool {
    l := ls[k]
    if l.depth != 0 || l.raw || len(l.text) == 0 { return false }
    c := l.text[0]
    return !is_space(c) && c != '}' && c != '{' && c != '#' && !is_comment(l.text)
}

// Does line k continue the item before it (a contract line, the body's
// brace, or text inside brackets)?
continues :: fn(ls: []Line, k: int) -> bool {
    l := ls[k]
    if l.depth != 0 || l.raw { return true }
    if is_blank(l.text) || is_comment(l.text) { return false }
    return is_space(l.text[0]) || l.text[0] == '{' || l.text[0] == '}'
}

// The doc comment of the item starting at line k (lex.comment.doc): the
// comment lines directly above it and its #tag lines.
doc_above :: fn(a: *Allocator, ls: []Line, k: int) -> (string, Error) {
    j := tags_top(ls, k)
    return comment_text(a, ls[doc_top(ls, j)..j])
}

// The first of the #tag lines directly above line k (k if none).
tags_top :: fn(ls: []Line, k: int) -> int {
    j := k
    while j > 0 && ls[j - 1].depth == 0 && str.starts_with(ls[j - 1].text, "#tag") { j -= 1 }
    return j
}

// The first of the comment lines directly above line k (k if none).
doc_top :: fn(ls: []Line, k: int) -> int {
    top := k
    while top > 0 && !ls[top - 1].raw && is_comment(ls[top - 1].text) { top -= 1 }
    return top
}

// The module doc: the comment lines at the top of the file.
file_doc :: fn(a: *Allocator, ls: []Line) -> (string, Error) {
    k := 0
    while k < len(ls) && is_comment(ls[k].text) { k += 1 }
    return comment_text(a, ls[..k])
}

// The text of comment lines: each line after its `//` and one space,
// joined with LF.
comment_text :: fn(a: *Allocator, ls: []Line) -> (string, Error) {
    b := str.builder(a)
    for i in 0..len(ls) {
        t := trim_left(ls[i].text)[2..]
        if len(t) > 0 && t[0] == ' ' { t = t[1..] }
        if i > 0 {
            err := str.append(&b, "\n")
            if err != ok { return _, err }
        }
        err := str.append(&b, t)
        if err != ok { return _, err }
    }
    return str.finish(&b), ok
}

// The module-scope items of a file.
scan_items :: fn(a: *Allocator, ls: []Line) -> (list.List(Item), Error) {
    items: list.List(Item) = list.init(a)
    k := 0
    while k < len(ls) {
        if !starts_item(ls, k) {
            k += 1
            continue
        }
        last := k
        while last + 1 < len(ls) && continues(ls, last + 1) { last += 1 }
        it, err := item_at(a, ls, k, last)
        if err != ok { return _, err }
        err = list.push(&items, it)
        if err != ok { return _, err }
        k = last + 1
    }
    return items, ok
}

item_at :: fn(a: *Allocator, ls: []Line, first: int, last: int) -> (Item, Error) {
    it := Item.{ first = first, last = last, kind = .other }
    t := ls[first].text
    if str.starts_with(t, "test \"") {
        it.kind = .test_decl
        end := skip_quoted(t, 5)
        it.name = t[6..max(end - 1, 6)]
        return it, ok
    }
    if !str.starts_with(t, "pub ") { return it, ok }
    it.kind = .pub_decl
    it.name = ident_at(t, 4)
    doc, err := doc_above(a, ls, first)
    if err != ok { return _, err }
    it.doc = doc
    text, err2 := join_lines(a, ls[first..last + 1])
    if err2 != ok { return _, err2 }
    head, err3 := head_of(a, text)
    if err3 != ok { return _, err3 }
    it.head = head
    return it, ok
}

is_ident :: fn(c: u8) -> bool {
    return c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '_'
}

ident_at :: fn(t: string, i: int) -> string {
    k := i
    while k < len(t) && is_ident(t[k]) { k += 1 }
    return t[i..k]
}

join_lines :: fn(a: *Allocator, ls: []Line) -> (string, Error) {
    b := str.builder(a)
    for i in 0..len(ls) {
        if i > 0 {
            err := str.append(&b, "\n")
            if err != ok { return _, err }
        }
        err := str.append(&b, ls[i].text)
        if err != ok { return _, err }
    }
    return str.finish(&b), ok
}

// What the reference shows of the declaration text t: a function's
// signature and contracts without its body, a struct with only its pub
// fields, anything else whole.
head_of :: fn(a: *Allocator, t: string) -> (string, Error) {
    v := str.find(t, "::")
    if v == none { return trim_right(t), ok }
    value := trim_left(t[unwrap(v) + 2..])
    if word_at(value, "fn") || word_at(value, "unsafe") || word_at(value, "#foreign") {
        return trim_right(t[..body_start(t, unwrap(v))]), ok
    }
    if word_at(value, "struct") { return struct_head(a, t) }
    return trim_right(t), ok
}

// Does s start with the word w?
word_at :: fn(s: string, w: string) -> bool {
    return str.starts_with(s, w) && (len(s) == len(w) || !is_ident(s[len(w)]))
}

// The offset of the brace that opens the body of the function declared
// by t (whose value starts after offset from), or len(t) if it has none.
// A brace after `.` (a literal) or after struct, union or enum (a type)
// opens no body.
body_start :: fn(t: string, from: int) -> int {
    depth := 0
    i := from
    while i < len(t) {
        c := t[i]
        if c == '"' || c == '\'' {
            i = skip_quoted(t, i)
            continue
        }
        if c == '/' && i + 1 < len(t) && t[i + 1] == '/' {
            while i < len(t) && t[i] != '\n' { i += 1 }
            continue
        }
        if c == '{' && depth == 0 && !opens_type(t, i) { return i }
        if c == '(' || c == '[' || c == '{' { depth += 1 }
        if c == ')' || c == ']' || c == '}' { depth -= 1 }
        i += 1
    }
    return len(t)
}

opens_type :: fn(t: string, i: int) -> bool {
    k := i
    while k > 0 && is_space(t[k - 1]) { k -= 1 }
    if k > 0 && t[k - 1] == '.' { return true }
    e := k
    while k > 0 && is_ident(t[k - 1]) { k -= 1 }
    w := t[k..e]
    return w == "struct" || w == "union" || w == "enum"
}

// A struct declaration with its internal fields left out: `{ … }` if it
// has no pub field, a `// …` line if it has some of both.
struct_head :: fn(a: *Allocator, t: string) -> (string, Error) {
    open := body_brace(t)
    nl := str.find(t, "\n")
    if nl == none {
        return one_line_struct(a, t, open)
    }
    ls, err := scan_lines(a, t)
    if err != ok { return _, err }
    lines := list.items(&ls)
    b := str.builder(a)
    err = str.append(&b, lines[0].text)
    if err != ok { return _, err }
    shown := 0
    hidden := 0
    pending := 0                // the first comment line not yet shown
    keep := false               // the field being continued is shown
    for k in 1..len(lines) - 1 {
        l := lines[k]
        if l.depth > 1 || l.raw {
            if keep {
                err = line_to(&b, l.text)
                if err != ok { return _, err }
            }
            continue
        }
        if is_comment(l.text) {
            if pending == 0 { pending = k }
            continue
        }
        if is_blank(l.text) {
            pending = 0
            continue
        }
        keep = str.starts_with(trim_left(l.text), "pub ")
        if keep {
            if pending > 0 {
                for c in pending..k {
                    err = line_to(&b, lines[c].text)
                    if err != ok { return _, err }
                }
            }
            err = line_to(&b, l.text)
            if err != ok { return _, err }
            shown += 1
        } else {
            hidden += 1
        }
        pending = 0
    }
    if shown == 0 && hidden > 0 {
        str.builder_release(&b)
        r, err2 := concat(a, trim_right(t[..open]), " { … }")
        return r, err2
    }
    if hidden > 0 {
        err = line_to(&b, "    // … internal fields")
        if err != ok { return _, err }
    }
    err = line_to(&b, lines[len(lines) - 1].text)
    if err != ok { return _, err }
    return str.finish(&b), ok
}

line_to :: fn(b: *str.Builder, s: string) -> Error {
    err := str.append(b, "\n")
    if err != ok { return err }
    return str.append(b, s)
}

concat :: fn(a: *Allocator, x: string, y: string) -> (string, Error) {
    b := str.builder(a)
    err := str.append(&b, x)
    if err == ok { err = str.append(&b, y) }
    if err != ok { return _, err }
    return str.finish(&b), ok
}

// The offset of the brace after `struct` in t.
body_brace :: fn(t: string) -> int {
    s := unwrap(str.find(t, "struct"))
    o := str.find(t[s..], "{")
    if o == none { return len(t) }
    return s + unwrap(o)
}

// A one-line struct `struct { pub a: T; b: U }` with its internal fields
// left out.
one_line_struct :: fn(a: *Allocator, t: string, open: int) -> (string, Error) {
    close := len(t) - 1
    while close > open && t[close] != '}' { close -= 1 }
    if close <= open { return trim_right(t), ok }
    b := str.builder(a)
    err := str.append(&b, trim_right(t[..open]))
    if err != ok { return _, err }
    err = str.append(&b, " {")
    if err != ok { return _, err }
    shown := 0
    hidden := 0
    body := t[open + 1..close]
    while len(body) > 0 {
        seg := body
        rest := ""
        if semi := str.find(body, ";") {
            seg = body[..semi]
            rest = body[semi + 1..]
        }
        f := trim_right(trim_left(seg))
        if str.starts_with(f, "pub ") {
            if shown > 0 { err = str.append(&b, ";") }
            if err == ok { err = str.append(&b, " ") }
            if err == ok { err = str.append(&b, f) }
            if err != ok { return _, err }
            shown += 1
        } else if len(f) > 0 {
            hidden += 1
        }
        body = rest
    }
    if shown == 0 && hidden == 0 {
        str.builder_release(&b)
        return trim_right(t), ok
    }
    if hidden > 0 {
        if shown > 0 { err = str.append(&b, ";") }
        if err == ok { err = str.append(&b, " …") }
    }
    if err == ok { err = str.append(&b, " }") }
    if err != ok { return _, err }
    return str.finish(&b), ok
}
