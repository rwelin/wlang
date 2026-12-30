// text.w: searching, cutting, splitting, trimming and case of strings.

// Reports whether s ends with suffix.
//
// Pure.
pub ends_with :: fn(s: string, suffix: string) -> bool {
    if len(suffix) > len(s) { return false }
    d := len(s) - len(suffix)
    for i in 0..len(suffix) {
        if s[d + i] != suffix[i] { return false }
    }
    return true
}

// Reports whether sub occurs at byte i of s.
at :: fn(s: string, i: int, sub: string) -> bool {
    if i + len(sub) > len(s) { return false }
    for k in 0..len(sub) {
        if s[i + k] != sub[k] { return false }
    }
    return true
}

// Returns the byte offset of the last occurrence of sub in s, or none.
//
// Cost: O(len(s) * len(sub)). Pure.
pub find_last :: fn(s: string, sub: string) -> ?int {
    i := len(s) - len(sub)
    while i >= 0 {
        if at(s, i, sub) { return i }
        i -= 1
    }
    return none
}

// Returns the number of non-overlapping occurrences of sub in s, counted
// from the start.
//
// Cost: O(len(s) * len(sub)). Pure.
pub count :: fn(s: string, sub: string) -> int
    requires len(sub) > 0
{
    n := 0
    i := 0
    while i + len(sub) <= len(s) {
        if at(s, i, sub) {
            n += 1
            i += len(sub)
        } else {
            i += 1
        }
    }
    return n
}

// Splits s around the first occurrence of sep: the text before it, the
// text after it, and true; or s, "" and false if sep does not occur.
//
// Both strings are views into s. Pure.
pub cut :: fn(s: string, sep: string) -> (before: string, after: string, found: bool) {
    if i := find(s, sep) { return s[..i], s[i + len(sep)..], true }
    return s, "", false
}

// Reports whether c is ASCII white space: space, tab, LF, VT, FF or CR.
is_space :: fn(c: u8) -> bool {
    return c == ' ' || (c >= 0x09 && c <= 0x0D)
}

// Returns s without its leading and trailing ASCII white space (space,
// tab, LF, VT, FF, CR).
//
// The result is a view into s. Pure.
pub trim :: fn(s: string) -> string {
    lo := 0
    hi := len(s)
    while lo < hi && is_space(s[lo]) { lo += 1 }
    while hi > lo && is_space(s[hi - 1]) { hi -= 1 }
    return s[lo..hi]
}

// Returns s without prefix if it starts with it, otherwise s.
//
// The result is a view into s. Pure.
pub trim_prefix :: fn(s: string, prefix: string) -> string {
    if starts_with(s, prefix) { return s[len(prefix)..] }
    return s
}

// Returns s without suffix if it ends with it, otherwise s.
//
// The result is a view into s. Pure.
pub trim_suffix :: fn(s: string, suffix: string) -> string {
    if ends_with(s, suffix) { return s[..len(s) - len(suffix)] }
    return s
}

// An iterator over the pieces of a string between the occurrences of a
// separator (`split`).
pub Split :: struct {
    rest: string
    sep:  string
    done: bool
}

// Returns an iterator over the pieces of s separated by sep: one more
// piece than sep occurs in s, so "" yields one empty piece and "a," the
// pieces "a" and "".
//
// The pieces are views into s.
pub split :: fn(s: string, sep: string) -> Split
    requires len(sep) > 0
{
    return Split.{ rest = s, sep = sep }
}

// Returns the next piece of it, or none after the last one.
pub split_next :: fn(it: *Split) -> ?string {
    if it.done { return none }
    if i := find(it.rest, it.sep) {
        piece := it.rest[..i]
        it.rest = it.rest[i + len(it.sep)..]
        return piece
    }
    it.done = true
    return it.rest
}

// An iterator over the fields of a string (`fields`).
pub Fields :: struct {
    rest: string
}

// Returns an iterator over the fields of s: its maximal runs of bytes that
// are not ASCII white space (as for `trim`). "" and "  " have none.
//
// The fields are views into s.
pub fields :: fn(s: string) -> Fields { return Fields.{ rest = s } }

// Returns the next field of it, or none after the last one.
pub fields_next :: fn(it: *Fields) -> ?string {
    s := it.rest
    i := 0
    while i < len(s) && is_space(s[i]) { i += 1 }
    if i == len(s) {
        it.rest = ""
        return none
    }
    j := i
    while j < len(s) && !is_space(s[j]) { j += 1 }
    it.rest = s[j..]
    return s[i..j]
}

// An iterator over the lines of a string (`lines`).
pub Lines :: struct {
    rest: string
}

// Returns an iterator over the lines of s, each without its LF and the CR
// before it, if any. A final line need not end with LF, and an LF at the
// end of s does not start another line: "a\nb\n" and "a\r\nb" both have
// the lines "a" and "b", and "" has none.
//
// The lines are views into s.
pub lines :: fn(s: string) -> Lines { return Lines.{ rest = s } }

// Returns the next line of it, or none after the last one.
pub lines_next :: fn(it: *Lines) -> ?string {
    s := it.rest
    if len(s) == 0 { return none }
    line := s
    if i := find(s, "\n") {
        line = s[..i]
        it.rest = s[i + 1..]
    } else {
        it.rest = ""
    }
    return trim_suffix(line, "\r")
}

// Returns the number of code points of s.
//
// Pure.
pub rune_count :: fn(s: string) -> int {
    n := 0
    for i in 0..len(s) {
        if s[i] & 0xC0 != 0x80 { n += 1 }
    }
    return n
}

// Reports whether b is valid UTF-8 (as `from_bytes` checks it).
//
// Pure.
pub valid_utf8 :: fn(b: []u8) -> bool { return utf8_error(b) < 0 }

// Reports whether x and y are equal when ASCII letters are compared
// without case; other bytes must be equal.
//
// Pure.
pub equal_fold_ascii :: fn(x: string, y: string) -> bool {
    if len(x) != len(y) { return false }
    for i in 0..len(x) {
        if lower(x[i]) != lower(y[i]) { return false }
    }
    return true
}

lower :: fn(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return c + 32 }
    return c
}

upper :: fn(c: u8) -> u8 {
    if c >= 'a' && c <= 'z' { return c - 32 }
    return c
}

// Returns a copy of s with the ASCII letters A-Z changed to a-z, in a new
// allocation from a.
//
// Free the result with `free`. Errors: `OutOfMemory`.
pub to_lower_ascii :: fn(a: *Allocator, s: string) -> (string, Error) {
    return map_ascii(a, s, false)
}

// Returns a copy of s with the ASCII letters a-z changed to A-Z, in a new
// allocation from a.
//
// Free the result with `free`. Errors: `OutOfMemory`.
pub to_upper_ascii :: fn(a: *Allocator, s: string) -> (string, Error) {
    return map_ascii(a, s, true)
}

map_ascii :: fn(a: *Allocator, s: string, up: bool) -> (string, Error) {
    if len(s) == 0 { return "", ok }
    blk := raw.Block.{}
    err := ok
    unsafe { blk, err = a.alloc(a.data, len(s), 1) }
    if err != ok { return _, err }
    out: []u8
    unsafe { out = raw.make_slice(u8, blk, len(s)) }
    for i in 0..len(s) {
        if up { out[i] = upper(s[i]) } else { out[i] = lower(s[i]) }
    }
    r := ""
    unsafe { r = raw.make_string(blk, len(s)) }     // ASCII changes keep UTF-8 valid
    return r, ok
}

// Returns the strings of parts with sep between each two, in a new
// allocation from a.
//
// Free the result with `free`. Errors: `OutOfMemory`.
pub join :: fn(a: *Allocator, parts: []string, sep: string) -> (string, Error) {
    b := builder(a)
    for p, i in parts {
        err := ok
        if i > 0 { err = append(&b, sep) }
        if err == ok { err = append(&b, p) }
        if err != ok {
            builder_release(&b)
            return _, err
        }
    }
    return finish(&b), ok
}

// Returns a copy of s in which every non-overlapping occurrence of old,
// counted from the start, is replaced by new, in a new allocation from a.
//
// Free the result with `free`. Errors: `OutOfMemory`.
pub replace :: fn(a: *Allocator, s: string, old: string, new: string) -> (string, Error)
    requires len(old) > 0
{
    b := builder(a)
    start := 0
    i := 0
    err := ok
    while i + len(old) <= len(s) && err == ok {
        if at(s, i, old) {
            err = append(&b, s[start..i])
            if err == ok { err = append(&b, new) }
            i += len(old)
            start = i
        } else {
            i += 1
        }
    }
    if err == ok { err = append(&b, s[start..]) }
    if err != ok {
        builder_release(&b)
        return _, err
    }
    return finish(&b), ok
}
