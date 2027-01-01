// std/path: slash-separated paths. They are spelled as POSIX and the `Fs`
// capability spell them. The functions are lexical: they look at the text only, never at a
// file system, so ".." after a symbolic link is not resolved. `base`,
// `dir` and `ext` return views; `clean` and `join` allocate. `match`
// matches shell-style patterns.
//
// Errors: `InvalidData` for a malformed pattern, with a `Detail`;
// `OutOfMemory`.
core :: import "std/core"
str  :: import "std/str"
mem  :: import "std/mem"
raw  :: import "std/raw"

// A pattern is malformed.
pub InvalidData :: core.InvalidData
// A sink of bytes (`core.Writer`), for `show`.
pub Writer :: core.Writer

// Reports whether p is absolute (starts with "/").
//
// Pure.
pub is_abs :: fn(p: string) -> bool { return len(p) > 0 && p[0] == '/' }

// The end of p without its trailing slashes (but keeping a leading one).
trimmed_end :: fn(p: string) -> int {
    n := len(p)
    while n > 1 && p[n - 1] == '/' { n -= 1 }
    return n
}

// Returns the last element of p: base("a/b.w") is "b.w", base("a/b/") is
// "b", base("/") is "/" and base("") is ".".
//
// The result is a view into p (or a constant). Pure.
pub base :: fn(p: string) -> string {
    if len(p) == 0 { return "." }
    n := trimmed_end(p)
    if n == 1 && p[0] == '/' { return "/" }
    i := n
    while i > 0 && p[i - 1] != '/' { i -= 1 }
    return p[i..n]
}

// Returns p without its last element and the slashes before it:
// dir("a/b/c") is "a/b", dir("a") is ".", dir("/a") is "/", dir("a//b/")
// is "a" (as POSIX dirname).
//
// The result is a view into p (or a constant). Pure.
pub dir :: fn(p: string) -> string {
    n := trimmed_end(p)
    i := n
    while i > 0 && p[i - 1] != '/' { i -= 1 }
    if i == 0 { return "." }
    while i > 0 && p[i - 1] == '/' { i -= 1 }
    if i == 0 { return "/" }
    return p[..i]
}

// Returns the extension of the last element of p: from its last "." on,
// or "" if it has none: ext("a/b.tar.gz") is ".gz", ext("a.d/b") is "".
//
// The result is a view into p. Pure.
pub ext :: fn(p: string) -> string {
    i := len(p)
    while i > 0 && p[i - 1] != '/' {
        if p[i - 1] == '.' { return p[i - 1..] }
        i -= 1
    }
    return ""
}

// Returns the shortest path that names what p names, lexically: one
// slash between elements, no "." elements, no ".." after an element that
// is not "..", and no ".." at the start of an absolute path; "." for an
// empty result. clean("a//b/./../c/") is "a/c", clean("/../x") is "/x".
//
// In a new allocation from a: free it with `str.free`. Errors:
// `OutOfMemory`.
pub clean :: fn(a: *Allocator, p: string) -> (string, Error) {
    if len(p) == 0 { return str.clone(a, ".") }
    out: []u8
    out = mem.make(a, len(p)) else return
    w := clean_into(out, p)
    if w == 0 {
        mem.free_slice(a, out)
        return str.clone(a, ".")
    }
    s := ""
    unsafe { s = raw.make_string(raw.slice_block(out), w) }   // whole elements of p: UTF-8
    return s, ok
}

// Writes the cleaned p to out (len(out) >= len(p)) and returns its length
// (0 for ".").
clean_into :: fn(out: []u8, p: string) -> int {
    n := len(p)
    rooted := p[0] == '/'
    w := 0
    r := 0
    dotdot := 0         // out[..dotdot] cannot be backtracked over
    if rooted {
        out[0] = '/'
        w = 1
        r = 1
        dotdot = 1
    }
    while r < n {
        if p[r] == '/' {
            r += 1
        } else if p[r] == '.' && (r + 1 == n || p[r + 1] == '/') {
            r += 1
        } else if p[r] == '.' && p[r + 1] == '.' && (r + 2 == n || p[r + 2] == '/') {
            r += 2
            if w > dotdot {
                w -= 1
                while w > dotdot && out[w] != '/' { w -= 1 }
            } else if !rooted {
                if w > 0 {
                    out[w] = '/'
                    w += 1
                }
                out[w] = '.'
                out[w + 1] = '.'
                w += 2
                dotdot = w
            }
        } else {
            if (rooted && w != 1) || (!rooted && w != 0) {
                out[w] = '/'
                w += 1
            }
            while r < n && p[r] != '/' {
                out[w] = p[r]
                w += 1
                r += 1
            }
        }
    }
    return w
}

// Returns the elements of parts joined with "/" and cleaned (`clean`);
// empty parts are left out, and "" if all are empty: join(a, "a", "../b",
// "c/") is "b/c".
//
// In a new allocation from a: free it with `str.free`. Errors:
// `OutOfMemory`.
pub join :: fn(a: *Allocator, parts: ..string) -> (string, Error) {
    b := str.builder(a)
    err := ok
    for p in parts {
        if len(p) == 0 { continue }
        if str.builder_len(&b) > 0 { err = str.append(&b, "/") }
        if err == ok { err = str.append(&b, p) }
        if err != ok { break }
    }
    if err != ok {
        str.builder_release(&b)
        return _, err
    }
    joined := str.finish(&b)
    if len(joined) == 0 { return "", ok }
    c, e2 := clean(a, joined)
    str.free(a, joined)
    return c, e2
}

// Where a pattern is malformed: the detail of `match`.
#tag core.shown_by(Detail, show)
pub Detail :: struct {
    pub offset: int     // the offset in the pattern
}

// Writes err and its detail to w as "pattern byte OFFSET: MSG" (no
// newline).
//
// Errors: the writer's.
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error {
    buf: [20]u8
    i := 20
    v := d.offset
    while true {
        i -= 1
        buf[i] = truncate(u8, cast(int, '0') + v % 10)
        v /= 10
        if v <= 0 { break }
    }
    e := w.write_str(w.data, "pattern byte ")
    if e == ok { e = w.write(w.data, buf[i..]) }
    if e == ok { e = w.write_str(w.data, ": ") }
    if e == ok { e = w.write_str(w.data, error_message(err)) }
    return e
}

// Reports whether name matches the shell pattern pattern as a whole: "*"
// matches any run of characters but "/", "?" any one character but "/",
// "[abc]", "[a-z]" and "[^a-z]" one character of (or not of) a set, and
// "\c" the character c.
//
// Characters are code points. Errors: `InvalidData` for a malformed
// pattern (an unclosed "[", a "\" at its end), at the offending byte;
// the pattern is checked even where name does not get that far. Cost:
// O(len(pattern) * len(name)). Pure.
pub match :: fn(pattern: string, name: string) -> (bool, Error(Detail)) {
    // validate the pattern first, so that the answer never hides an error
    k := 0
    while k < len(pattern) {
        c := pattern[k]
        if c == '\\' {
            if k + 1 == len(pattern) { return _, InvalidData, Detail.{ offset = k } }
            k += 2
        } else if c == '[' {
            end := class_end(pattern, k)
            if end < 0 { return _, InvalidData, Detail.{ offset = k } }
            k = end
        } else {
            k += 1
        }
    }
    // backtracking over the last star only: linear restarts
    p := 0
    n := 0
    star := -1          // the pattern offset after the last "*"
    star_n := 0         // where in name that star's match ends now
    while n < len(name) {
        if p < len(pattern) && pattern[p] == '*' {
            p += 1
            star = p
            star_n = n
            continue
        }
        r, size := str.decode(name, n)
        if p < len(pattern) && r != '/' {
            if np := one(pattern, p, r) {
                p = np
                n += size
                continue
            }
        } else if p < len(pattern) && r == '/' && pattern[p] == '/' {
            p += 1
            n += 1
            continue
        }
        // mismatch: let the last star take one more character, unless it
        // would take a "/"
        if star < 0 { return false, ok }
        r2, size2 := str.decode(name, star_n)
        if r2 == '/' { return false, ok }
        star_n += size2
        p = star
        n = star_n
    }
    while p < len(pattern) && pattern[p] == '*' { p += 1 }
    return p == len(pattern), ok
}

// The offset after the class that starts at pattern[k] == '[', or -1 if
// it is not closed.
class_end :: fn(pattern: string, k: int) -> int {
    i := k + 1
    if i < len(pattern) && pattern[i] == '^' { i += 1 }
    first := true
    while i < len(pattern) {
        c := pattern[i]
        if c == ']' && !first { return i + 1 }
        if c == '\\' {
            if i + 1 == len(pattern) { return -1 }
            i += 1
        }
        i += 1
        first = false
    }
    return -1
}

// If the pattern item at pattern[p] (not "*") matches the character r
// (not "/"), the offset after the item; otherwise none.
one :: fn(pattern: string, p: int, r: rune) -> ?int {
    c := pattern[p]
    if c == '?' { return p + 1 }
    if c == '\\' {
        q, size := str.decode(pattern, p + 1)
        if q == r { return p + 1 + size }
        return none
    }
    if c == '[' {
        end := class_end(pattern, p)
        i := p + 1
        negate := false
        if pattern[i] == '^' {
            negate = true
            i += 1
        }
        found := false
        while i < end - 1 {
            lo, s1 := class_char(pattern, i)
            i += s1
            hi := lo
            if i + 1 < end - 1 && pattern[i] == '-' {
                h, s2 := class_char(pattern, i + 1)
                hi = h
                i += 1 + s2
            }
            if r >= lo && r <= hi { found = true }
        }
        if found != negate { return end }
        return none
    }
    q, size := str.decode(pattern, p)
    if q == r { return p + size }
    return none
}

// The character of a class at pattern[i] (an escape or a code point) and
// its size in bytes.
class_char :: fn(pattern: string, i: int) -> (rune, int) {
    if pattern[i] == '\\' {
        r, size := str.decode(pattern, i + 1)
        return r, size + 1
    }
    return str.decode(pattern, i)
}
