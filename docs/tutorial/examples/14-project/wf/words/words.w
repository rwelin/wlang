// Words of a text, and how often each occurs.

list    :: import "std/list"
map     :: import "std/map"
mem     :: import "std/mem"
sort    :: import "std/sort"
str     :: import "std/str"
unicode :: import "std/unicode"

// ---- splitting a text into words ----------------------------------------

// An iterator over the words of a text: runs of letters, digits and
// apostrophes.
pub Words :: struct {
    text: string
    pos:  int
}

// Returns an iterator over the words of text.
pub words :: fn(text: string) -> Words {
    return .{ text = text, pos = 0 }
}

is_word_rune :: fn(r: rune) -> bool {
    return unicode.is_letter(r) || unicode.is_digit(r) || r == '\''
}

// Returns the next word, a view of the text, or none at the end.
pub next :: fn(it: *Words) -> ?string {
    start := -1
    while it.pos < len(it.text) {
        r, size := str.decode(it.text, it.pos)
        if is_word_rune(r) {
            if start < 0 { start = it.pos }
        } else if start >= 0 {
            return it.text[start..it.pos]
        }
        it.pos += size
    }
    if start >= 0 {
        return it.text[start..]
    }
    return none
}

// ---- counting ---------------------------------------------------------------

pub Entry :: struct {
    pub word:  string
    pub count: int
}

// The number of times each word occurs, ignoring case.
pub Counter :: struct {
    alloc:   *Allocator
    entries: list.List(Entry)                       // owns the words
    index:   map.Map(string, int, map.STRING)   // word -> entry
    total:   int
}

// Returns an empty counter that allocates from a; free it with release.
pub counter :: fn(a: *Allocator) -> Counter {
    return .{
        alloc = a,
        entries = list.init(Entry, a),
        index = map.init(string, int, map.STRING, a),
    }
}

// Frees c's memory.
pub release :: fn(c: *Counter) {
    for e in list.items(&c.entries) {
        str.free(c.alloc, e.word)
    }
    list.release(&c.entries)
    map.release(&c.index)
}

// Returns word in lower case, in memory from a.
lower :: fn(a: *Allocator, word: string) -> (string, Error) {
    b := str.builder(a)
    for r in word {
        err := str.append_rune(&b, unicode.to_lower(r))
        if err != ok {
            str.builder_release(&b)
            return _, err
        }
    }
    return str.finish(&b), ok
}

// Counts one occurrence of word.
pub add :: fn(c: *Counter, word: string) -> Error
    requires len(word) > 0
    ensures  c.total == old(c.total) + 1
{
    key, err := lower(c.alloc, word)
    if err != ok { return err }
    if i := map.get(&c.index, key) {
        str.free(c.alloc, key)                      // c has its own copy
        list.items(&c.entries)[i].count += 1
        c.total += 1
        return ok
    }
    err = list.push(&c.entries, .{ word = key, count = 1 })
    if err != ok {
        str.free(c.alloc, key)
        return err
    }
    err = map.put(&c.index, key, list.count(&c.entries) - 1)
    if err != ok {
        _ = list.pop(&c.entries)
        str.free(c.alloc, key)
        return err
    }
    c.total += 1
    return ok
}

// Counts every word of text.
pub add_text :: fn(c: *Counter, text: string) -> Error {
    it := words(text)
    while w := next(&it) {
        err := add(c, w)
        if err != ok { return err }
    }
    return ok
}

// Returns the number of words counted.
pub total :: fn(c: *Counter) -> int {
    return c.total
}

// Returns how often word occurred (in lower case).
pub count :: fn(c: *Counter, word: string) -> int {
    if i := map.get(&c.index, word) { return list.get(&c.entries, i).count }
    return 0
}

// ---- the most frequent words ------------------------------------------------

// More frequent first; equally frequent words in alphabetical order.
before :: fn(x: Entry, y: Entry) -> bool {
    if x.count != y.count { return x.count > y.count }
    return str.compare(x.word, y.word) < 0
}

// Returns at most n entries, the most frequent first, in memory from a;
// free the slice with mem.free_slice. The words are views into c.
pub top :: fn(c: *Counter, a: *Allocator, n: int) -> (entries: []Entry, err: Error)
    requires n >= 0
    ensures  len(entries) <= n && sort.is_sorted(entries, before)
{
    all := list.items(&c.entries)
    sorted, err := mem.make(Entry, a, len(all))
    if err != ok { return _, err }
    mem.copy(sorted, all)
    sort.sort(sorted, before)
    if len(sorted) <= n { return sorted, ok }
    result, err2 := mem.make(Entry, a, n)
    if err2 != ok {
        mem.free_slice(a, sorted)
        return _, err2
    }
    mem.copy(result, sorted[..n])
    mem.free_slice(a, sorted)
    return result, ok
}
