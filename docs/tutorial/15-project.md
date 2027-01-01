# 15. Project: a word-frequency tool

This chapter builds a complete program, `wf`, which prints the most
frequent words of some text files or of its standard input. It uses
most of what the earlier chapters introduced: a module with an opaque
type, an iterator, a map and a list, sorting with a contract, error
details across layers, and tests that check for leaks and for running
out of memory.

```
wf/
  main.w              the command: arguments, files, output
  words/
    words.w           splitting text into words, counting, sorting
    words_test.w      the module's tests
```

## Running it

The chapter's directory has a poem by Edward Lear, and a file that is
not UTF-8:

<!-- output: 15-project/wf.out -->
```console
$ w1 run wf -n 5 lear.txt
   5 a
   5 pussy
   4 are
   4 the
   4 you
(67 words)
$ printf 'to be or not to be\n' | w1 run wf -n 3
   2 be
   2 to
   1 not
(6 words)
$ w1 run wf -n 3 lear.txt latin1.txt missing.txt
wf: latin1.txt: byte 3: invalid UTF-8
wf: open missing.txt: not found
   5 a
   5 pussy
   4 are
(67 words)
[exit status 1]
$ w1 run wf -n x
usage: wf [-n N] [FILE...]
[exit status 2]
$ w1 test --all wf
test "words are runs of letters" ... ok
test "counting ignores case" ... ok
test "top sorts by count, then alphabetically" ... ok
test "add survives running out of memory" ... ok
4 passed, 0 failed
```

## The `words` module

<!-- example: 15-project/wf/words/words.w -->
```w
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
        entries = list.init(a),
        index = map.init(a),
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
        str.append_rune(&b, unicode.to_lower(r)) else err {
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
    key := lower(c.alloc, word) else err { return err }
    if i := map.get(&c.index, key) {
        str.free(c.alloc, key)                      // c has its own copy
        list.items(&c.entries)[i].count += 1
        c.total += 1
        return ok
    }
    err := list.push(&c.entries, .{ word = key, count = 1 })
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
        add(c, w) else err { return err }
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
    sorted: []Entry
    sorted = mem.make(a, len(all)) else err { return _, err }
    mem.copy(sorted, all)
    sort.sort(sorted, before)
    if len(sorted) <= n { return sorted, ok }
    result: []Entry
    result = mem.make(a, n) else err {
        mem.free_slice(a, sorted)
        return _, err
    }
    mem.copy(result, sorted[..n])
    mem.free_slice(a, sorted)
    return result, ok
}
```

**The iterator.** `Words` holds the text and a position, and `next`
returns the next word as a **view** of the text, a substring that copies
nothing, or `none` at the end. A caller loops with
`while w := next(&it) { … }`. This is the shape of every iterator in W
(and in the standard library): a struct, a constructor named for what
it yields, and a `next` that returns an optional. `str.decode` decodes
the rune at a byte offset and returns its size, so the loop can step
through UTF-8 by hand. `pos` always advances by whole runes, so every
slice `next` makes starts and ends on a code point boundary, even where
a separator is not ASCII, such as the em dash in `panic—the`.

A word is a run of letters, digits and apostrophes. `std/unicode`
knows which runes are letters, so `café's` is one word and the em dash
of `panic—the` separates two.

**The counter.** `Counter`'s fields are all internal: users create it
with `counter`, feed it with `add_text`, ask with `count`, `total` and
`top`, and free it with `release`. It keeps every distinct word once, as
an `Entry` in a `list.List`, and a `map.Map` from each word to its
entry's index. The list **owns** the strings; the map's keys are the
same strings, so `release` frees each word once.

`add` lower-cases its word into a new string (`str.Builder`,
`append_rune` and `unicode.to_lower`), then looks it up. If the word is known, it frees the new
copy and increments the entry. Its `ensures` clause states the one
thing every call does, whatever path it takes: `total` goes up by one.

Every allocating path cleans up after a failure: if `list.push` or
`map.put` returns `OutOfMemory`, `add` frees the key (and takes the
entry back off the list) before it returns the error, so the counter is
unchanged. That is the standard library's rule too, and it is what lets
a caller continue after an error.

**Sorting.** `top` names its results, `entries` and `err`, only so
that its `ensures` clause can talk about `entries`; the names are not
variables (chapter 3), so the `err` of its `else` clauses is an
ordinary local of each block. `top` copies the entries, sorts them with `std/sort` and
returns at most `n` of them in memory from the caller's allocator. Its
doc comment says what a caller must know: how to free the result
(`mem.free_slice`), and that the words are views into the counter,
valid while it lives.

`sort.sort(xs, $less)` is generic over the element type and takes the
comparison as a **compile-time parameter**. Each instantiation calls
`before` directly, so `sort.is_sorted(entries, before)` is a pure
function, and `top`'s postcondition can state that the result is
sorted. A function *value* could not be called there, because a call
through a function value could do anything. So the contract checks the
ordering on every call, and documents it for every reader.

## The tests

<!-- example: 15-project/wf/words/words_test.w -->
```w
check   :: import "std/check"
testing :: import "std/testing"

test "words are runs of letters" {
    it := words("Don't panic—the café's open, 24/7!")
    expected := [_]string.{ "Don't", "panic", "the", "café's", "open", "24", "7" }
    for want in expected {
        @check.eq(unwrap(next(&it)), want)
    }
    @check.eq(next(&it) == none, true)
}

test "counting ignores case" (sys: *System) {
    c := counter(sys.alloc)
    defer release(&c)
    @check.eq(add_text(&c, "The cat saw the other cat. THE END, Ünïcode ünïcode"), ok)
    @check.eq(total(&c), 10)
    @check.eq(count(&c, "the"), 3)
    @check.eq(count(&c, "cat"), 2)
    @check.eq(count(&c, "dog"), 0)
    @check.eq(count(&c, "ünïcode"), 2)
}

test "top sorts by count, then alphabetically" (sys: *System) {
    c := counter(sys.alloc)
    defer release(&c)
    @check.eq(add_text(&c, "b a c b a b"), ok)
    top2, err := top(&c, sys.alloc, 2)
    @check.eq(err, ok)
    defer mem.free_slice(sys.alloc, top2)
    @check.eq(len(top2), 2)
    @check.eq(top2[0].word, "b")
    @check.eq(top2[1].word, "a")
    @check.eq(top2[1].count, 2)
}

sum_of_counts :: fn(c: *Counter) -> int {
    n := 0
    for e in list.items(&c.entries) { n += e.count }
    return n
}

// Every allocation add makes fails once: the counter must stay as it
// was, and nothing may leak.
test "add survives running out of memory" (sys: *System) {
    n := 0
    while true {
        f := testing.failing(sys.alloc, n)
        a := testing.failing_allocator(&f)
        c := counter(&a)
        err := add_text(&c, "one two one")
        if err == ok {
            @check.eq(total(&c), 3)
            release(&c)
            break
        }
        @check.eq(err, testing.OutOfMemory)
        @check.eq(sum_of_counts(&c), total(&c))      // still consistent
        release(&c)
        n += 1
    }
    @check.eq(n, 7)          // the run that succeeded made 7 allocations
}
```

`words_test.w` is another file of the module `words`, so the tests can
call `count` and `words` directly and see internal declarations such as
`c.entries`. All files of a module share one namespace, imports
included: this file uses `mem` and `list`, imported by `words.w`, and
importing them again would be an error. The tests that take `sys` check
for leaks, so `release` and the `mem.free_slice` of `top`'s result are
tested too.

The last test is an **out-of-memory sweep**. `testing.failing(parent,
n)` is an allocator whose first `n` allocations succeed and whose later
ones fail with `OutOfMemory`. The test runs `add_text` with n = 0, 1,
2, … until it succeeds, and checks after each failure that the counter
is still consistent; the leak checker, underneath, checks that each
failed attempt freed what it allocated. Error paths are the code that
runs least often, and this is how to run every one of them. (`std/testing`
also has `faulty_reader`, a reader that delivers its data in small
pieces and can fail at a chosen offset.)

## The command

<!-- example: 15-project/wf/main.w -->
```w
// wf: prints the most frequent words of its input.
//
//     wf [-n N] [FILE...]
//
// With no FILE, wf reads standard input.

fmt   :: import "std/fmt"
fs    :: import "std/fs"
io    :: import "std/io"
mem   :: import "std/mem"
str   :: import "std/str"
words :: import "words"

pub Usage :: error "usage: wf [-n N] [FILE...]"

MAX_INPUT :: 1 << 30        // bytes read from standard input at most

Options :: struct {
    top:   int
    files: []string
}

parse_args :: fn(args: []string) -> (Options, Error) {
    opts := Options.{ top = 10, files = args }
    if len(args) >= 1 && args[0] == "-n" {
        if len(args) < 2 { return _, Usage }
        n := str.parse_int(args[1], 10) else { return _, Usage }
        if n < 0 { return _, Usage }
        opts.top = n
        opts.files = args[2..]
    }
    return opts, ok
}

// Where counting failed: reading a file, decoding its text, or another
// step (the zero value).
pub Detail :: union {
    other
    read: fs.Detail
    text: str.Detail
}

show :: fn(w: *io.Writer, err: Error, name: string, d: Detail) -> Error {
    switch d {
    case .read(r): return fs.show(w, err, r)
    case .text(t):
        e := fmt.print(w, "%: ", name)
        if e != ok { return e }
        return str.show(w, err, t)
    case .other:   return fmt.print(w, "%: %", name, error_message(err))
    }
}

// Counts the words of data, which is named name.
count_bytes :: fn(c: *words.Counter, a: *Allocator, data: []u8) -> Error(Detail) {
    text := str.from_bytes(a, data) else err, d { return err, .text(d) }
    defer str.free(a, text)
    return words.add_text(c, text)
}

// Counts the words of the file path, which it reads through f.
count_file :: fn(c: *words.Counter, f: *fs.Fs, a: *Allocator, path: string) -> Error(Detail) {
    data := fs.read_all(f, a, path) else err, d { return err, .read(d) }
    defer mem.free_slice(a, data)
    return count_bytes(c, a, data)
}

// Counts the words of everything r delivers, up to MAX_INPUT bytes.
count_stream :: fn(c: *words.Counter, r: *io.Reader, a: *Allocator) -> Error(Detail) {
    data := io.read_all(r, a, MAX_INPUT) else err { return err }
    defer mem.free_slice(a, data)
    return count_bytes(c, a, data)
}

// Writes "wf: ", then the failure, as one line.
report :: fn(w: *io.Writer, err: Error, name: string, d: Detail) {
    _ = io.write_str(w, "wf: ")
    _ = show(w, err, name, d)
    _ = io.write_str(w, "\n")
}

main :: fn(sys: *System) -> int {
    opts := parse_args(sys.args[1..]) else err {
        _ = fmt.print(sys.stderr, "%\n", error_message(err))
        return 2
    }
    c := words.counter(sys.alloc)
    defer words.release(&c)
    status := 0
    if len(opts.files) == 0 {
        count_stream(&c, sys.stdin, sys.alloc) else err, d {
            report(sys.stderr, err, "-", d)
            return 1
        }
    }
    for path in opts.files {
        count_file(&c, sys.fs, sys.alloc, path) else err, d {
            report(sys.stderr, err, path, d)
            status = 1
            continue
        }
    }
    top := words.top(&c, sys.alloc, opts.top) else err {
        report(sys.stderr, err, "-", .other)
        return 1
    }
    defer mem.free_slice(sys.alloc, top)
    for e in top {
        _ = fmt.print(sys.stdout, "% %\n", fmt.pad(4, e.count), e.word)
    }
    _ = fmt.print(sys.stdout, "(% words)\n", words.total(&c))
    return status
}
```

- `main` handles the arguments and the output, and gives every other
  function only the capabilities it needs: `count_file` reads files
  through an `*fs.Fs`, and `count_stream` reads from an `*io.Reader`,
  which is `sys.stdin` here and can be a fake in a test.
- `parse_args` returns an `Options` or `Usage`. `main` prints the
  message and returns 2, the conventional exit status for a usage error.
- `str.parse_int(s, 10)` parses the number after `-n`; any error, or a
  negative number, is a usage error.
- `io.read_all` reads standard input to its end, up to a limit: a
  program that reads unbounded input into memory should say how much it
  accepts.
- `count_bytes` turns bytes into a string with `str.from_bytes`, which
  rejects invalid UTF-8 with a `str.Detail` holding the offset of the
  first bad byte; `str.show` prints it. The string must be valid for
  the word iterator's slicing to be safe, and the type system
  guarantees it is.
- `str.from_bytes` **copies** the bytes, so for a moment `wf` holds
  each file twice. `str.view_bytes` would make a string that views the
  bytes without a copy, but it is `unsafe`: a string must never change,
  and nothing would stop the program from changing the bytes under it.
  Copying is the safe default; the unsafe view is for code that has
  measured the copy and can promise to leave the bytes alone.
- Every failure is reported by `report`, as one line that starts with
  `wf: `.
- `Detail` is the detail of the counting functions: which step failed,
  with the callee's own detail as payload. Its first variant has no
  payload, so the zero value, which a caller gets for an error returned
  without a detail (an `OutOfMemory` from `add_text`), is `.other`.
  `return words.add_text(c, text)` forwards an `Error` without a detail
  from a function that returns `Error(Detail)`, which chapter 8 showed
  is allowed: there is no detail to lose.
- A file that can't be read doesn't stop the program: `main` reports
  it, counts the other files, and exits with 1.
- `fmt.pad(4, e.count)` right-aligns the count in four columns.

## What the checks caught

The first version of `add`, with a map that owned the words, looked
like this:

```w
    if n := map.get(&c.counts, key) {
        str.free(c.alloc, key)                      // the map has its own copy
        c.total += 1
        return map.put(&c.counts, key, n + 1)
    }
```

It frees the string `key` and then passes it to `map.put`, a classic
use after free. In C it might well have worked, until it didn't. The
first test run said:

```console
$ w1 test --all wf
test "words are runs of letters" ... ok
test "counting ignores case" ... FAIL
trap: stale: reference expects generation 1, heap header has generation 2
  at std/map/map.w:91:28 in std/map.hash_string
```

The trap is in the standard library, where the stale string was first
read, and the report doesn't yet name the call in your code that led
there (a leak report does, chapter 11). But it names the kind of bug
exactly: a string was used after it was freed, and `add` has only one
`str.free`. The version above, in which the list owns the words, is the
fix.

## Where to go from here

Things to try with `wf` (no solutions: these are yours):

- add a `-i` option that keeps case, by passing a flag through to the
  counter;
- write your own sort instead of `sort.sort`, and keep `top`'s
  postcondition: it will tell you if you get it wrong;
- test `count_stream` with `testing.faulty_reader`, which delivers the
  input in small pieces and can fail at a chosen offset: the counts
  must not change, and an error must come out as an error;
- add a `-json` option that writes the result as a JSON array with
  `fmt` (`fmt.quote` quotes a string);
- parse the arguments with `std/cli` instead of by hand;
- build it with `w1 build --target=linux-aarch64` or `--target=c` and
  run it on a large file.

This tutorial left some of W out. The [Tour](../tour/README.md) gives
an overview of the whole language, and the [specification](../spec.md)
has the exact rules:

- `distinct` types, which make a new type with the representation of
  another (`Meters :: distinct f64`, spec §5.18);
- `switch` on the dynamic type of an `any` (spec §8.7);
- `unsafe` code, raw pointers and calling C with `#foreign` (spec §14);
- `bytes`, an immutable view of bytes without the UTF-8 promise, for
  binary data computed at compile time and stored in the program (spec
  §5.22);
- concurrency: parallel loops and tasks are specified or planned (spec
  §15) but not implemented yet.

For the library, read the [standard library reference](../std/README.md).
