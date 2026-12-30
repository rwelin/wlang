// intern: the identifier table.  Every distinct spelling gets a small
// positive id (u32); id 0 is never used.  Ids 1..NUM_KEYWORDS are the
// keywords in the order of `KEYWORDS` (the lexer maps them to token kinds),
// followed by the directive names (`#run` …, see `DIRECTIVES`).
//
// Lookup is open addressing over a power-of-two table of ids, keyed by a
// 32-bit FNV-1a hash that the lexer computes while scanning, so interning
// an identifier costs one probe sequence and one byte comparison.
str :: import "std/str"
vec :: import "vec"

// The keywords (spec §2.5), in the order of the keyword token kinds.
pub KEYWORDS :: [31]string.{
    "assert", "audit", "break", "case", "continue", "defer", "distinct",
    "else", "ensures", "enum", "error", "false", "fn", "for",
    "if", "import", "in", "none", "parallel", "pub", "reduce",
    "requires", "return", "struct", "switch", "test", "true", "union",
    "unsafe", "while", "worker",
}
pub NUM_KEYWORDS : u32 : 31

// The known directive names (spec §2.6), ids NUM_KEYWORDS+1 ….
pub DIRECTIVES :: [11]string.{
    "run", "foreign", "zone", "count", "unchecked", "insert", "system", "export",
    "quote", "tag", "lint",
}
pub FIRST_DIRECTIVE : u32 : 32
pub LAST_DIRECTIVE : u32 : 42

pub FNV_BASIS : u32 : 0x811c9dc5
pub FNV_PRIME : u32 : 0x01000193

pub Interner :: struct {
    pub names: vec.Vec(string)  // names.items[id]; slot 0 unused
    hashes:    vec.Vec(u32)     // hashes.items[id]
    table:     []u64            // 0 = empty, else hash << 32 | id
    alloc:     *Allocator
    bases:     vec.Vec(u32)     // per id (from the first alias on): the id an alias stands for, 0 if none
    tags:      vec.Vec(u32)     // per id: the alias's tag
}

pub hash_bytes :: fn(b: []u8) -> u32 {
    h := FNV_BASIS
    for c in b { h = (h ^ cast(u32, c)) *% FNV_PRIME }
    return h
}

pub hash_string :: fn(s: string) -> u32 {
    h := FNV_BASIS
    for i in 0..len(s) { h = (h ^ cast(u32, s[i])) *% FNV_PRIME }
    return h
}

// A new table holding the keywords and directive names.
pub init :: fn(a: *Allocator) -> Interner {
    t := Interner.{ alloc = a }
    t.table = vec.make(u64, a, 1024)
    vec.push(&t.names, a, "")
    vec.push(&t.hashes, a, 0)
    for k in KEYWORDS { _ = intern_string(&t, k) }
    for d in DIRECTIVES { _ = intern_string(&t, d) }
    return t
}

pub release :: fn(t: *Interner) {
    for i in 1..t.names.n { str.free(t.alloc, t.names.items[i]) }
    vec.free(&t.names, t.alloc)
    vec.free(&t.hashes, t.alloc)
    vec.free_slice(t.alloc, t.table)
    vec.free(&t.bases, t.alloc)
    vec.free(&t.tags, t.alloc)
}

pub count :: fn(t: *Interner) -> int { return t.names.n - 1 }

pub name :: fn(t: *Interner, id: u32) -> string { return t.names.items[id] }

same :: fn(s: string, b: []u8, lo: int, hi: int) -> bool {
    if len(s) != hi - lo { return false }
    for i in 0..len(s) {
        if s[i] != b[lo + i] { return false }
    }
    return true
}

// The id of the spelling b[lo..hi], whose hash (FNV-1a over those bytes)
// is h; the bytes must be valid UTF-8 (the lexer only interns ASCII).
pub intern :: fn(t: *Interner, b: []u8, lo: int, hi: int, h: u32) -> u32 {
    tab := t.table
    mask := len(tab) - 1
    i := cast(int, h) & mask
    while true {
        e := tab[i]
        if e == 0 { break }
        if truncate(u32, e >> 32) == h {
            id := truncate(u32, e)
            if same(t.names.items[id], b, lo, hi) { return id }
        }
        i = (i + 1) & mask
    }
    s, err := str.from_bytes(t.alloc, b[lo..hi])
    if err != ok { panic("intern: invalid name bytes") }
    return insert(t, i, s, h)
}

pub intern_string :: fn(t: *Interner, s: string) -> u32 {
    h := hash_string(s)
    mask := len(t.table) - 1
    i := cast(int, h) & mask
    while true {
        e := t.table[i]
        if e == 0 { break }
        id := truncate(u32, e)
        if truncate(u32, e >> 32) == h && t.names.items[id] == s { return id }
        i = (i + 1) & mask
    }
    c, err := str.clone(t.alloc, s)
    if err != ok { panic("out of memory") }
    return insert(t, i, c, h)
}

// A new id spelled like `base` that `intern` never returns: the name of a
// hygienic identifier (spec macro.hyg.context), which binds and resolves
// only by this id.  `tag` is the caller's (its context).
pub alias :: fn(t: *Interner, base: u32, tag: u32) -> u32 {
    c, err := str.clone(t.alloc, t.names.items[base])
    if err != ok { panic("out of memory") }
    id := cast(u32, t.names.n)
    vec.push(&t.names, t.alloc, c)
    vec.push(&t.hashes, t.alloc, t.hashes.items[base])
    while t.bases.n < t.names.n {
        vec.push(&t.bases, t.alloc, 0)
        vec.push(&t.tags, t.alloc, 0)
    }
    t.bases.items[id] = base
    t.tags.items[id] = tag
    return id
}

// The id an alias stands for (id itself if it is not an alias).
pub base :: fn(t: *Interner, id: u32) -> u32 {
    if cast(int, id) < t.bases.n && t.bases.items[id] != 0 { return t.bases.items[id] }
    return id
}

pub is_alias :: fn(t: *Interner, id: u32) -> bool { return cast(int, id) < t.bases.n && t.bases.items[id] != 0 }

// The tag of alias id.
pub tag :: fn(t: *Interner, id: u32) -> u32 { return t.tags.items[id] }

// Adds the new name s at empty slot i.
insert :: fn(t: *Interner, i: int, s: string, h: u32) -> u32 {
    id := cast(u32, t.names.n)
    vec.push(&t.names, t.alloc, s)
    vec.push(&t.hashes, t.alloc, h)
    t.table[i] = (cast(u64, h) << 32) | cast(u64, id)
    if t.names.n * 2 > len(t.table) { rehash(t) }
    return id
}

rehash :: fn(t: *Interner) {
    n := 2 * len(t.table)
    tab := vec.make(u64, t.alloc, n)
    mask := n - 1
    for id in 1..t.names.n {
        if is_alias(t, cast(u32, id)) { continue }
        h := t.hashes.items[id]
        i := cast(int, h) & mask
        while tab[i] != 0 { i = (i + 1) & mask }
        tab[i] = (cast(u64, h) << 32) | cast(u64, id)
    }
    vec.free_slice(t.alloc, t.table)
    t.table = tab
}

test "keywords come first, names are unique" (sys: *System) {
    t := init(sys.alloc)
    defer release(&t)
    assert(count(&t) == cast(int, NUM_KEYWORDS) + 11)
    assert(name(&t, 1) == "assert" && name(&t, 31) == "worker")
    assert(name(&t, FIRST_DIRECTIVE) == "run" && name(&t, LAST_DIRECTIVE) == "lint")
    src := [9]u8.{ 'x', ' ', 'f', 'o', 'r', ' ', 'x', 'y', 'x' }
    b := src[..]
    x1 := intern(&t, b, 0, 1, hash_bytes(b[0..1]))
    kw := intern(&t, b, 2, 5, hash_bytes(b[2..5]))
    xy := intern(&t, b, 6, 8, hash_bytes(b[6..8]))
    x2 := intern(&t, b, 8, 9, hash_bytes(b[8..9]))
    assert(x1 == x2 && x1 != xy && name(&t, xy) == "xy")
    assert(name(&t, kw) == "for" && kw == 14)
}

test "growth keeps every id" (sys: *System) {
    t := init(sys.alloc)
    defer release(&t)
    buf: [3]u8
    ids: [2000]u32
    for i in 0..2000 {
        buf[0] = truncate(u8, 'A' + i % 26)
        buf[1] = truncate(u8, 'a' + (i / 26) % 26)
        buf[2] = truncate(u8, 'a' + i / 676)
        b := buf[..]
        ids[i] = intern(&t, b, 0, 3, hash_bytes(b))
    }
    for i in 0..2000 {
        buf[0] = truncate(u8, 'A' + i % 26)
        buf[1] = truncate(u8, 'a' + (i / 26) % 26)
        buf[2] = truncate(u8, 'a' + i / 676)
        b := buf[..]
        id := intern(&t, b, 0, 3, hash_bytes(b))
        assert(id == ids[i])
    }
    assert(count(&t) == cast(int, NUM_KEYWORDS) + 11 + 2000)
}
