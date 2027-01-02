// trap.w: trap reports (spec §17.2):
//
//   trap: KIND: MESSAGE
//     at LOCATION in FUNCTION
//     condition: TEXT
//     called from LOCATION
//
// A report starts with `head` or one of the message functions below
// (which write the head and the message of one kind of trap), and ends
// with `location`.
raw :: import "std/raw"

// The u32 fields of a row of a program's site table: the spans (offset,
// length) of the kind, location, function, condition and notes texts, and
// 1 if the function is in std (SITE_STD), else 0. The compiler writes the
// table (its backend's site_text); std/rt reads it.
pub SITE_FIELDS :: 11
pub SITE_STD    :: 10

// "trap: KIND: " (the message follows).
pub head :: fn(w: *Writer, kind: string) {
    put(w, "trap: ")
    put(w, kind)
    put(w, ": ")
}

// Ends the message line, then the location lines of a trap at loc in
// func, with the condition text cond and the location `caller` of the
// call whose precondition failed, or for a trap in std of the innermost
// call in non-std code (each "" when absent; no lines without loc).
pub location :: fn(w: *Writer, loc: string, func: string, cond: string, caller: string) {
    put(w, "\n")
    if len(loc) == 0 { return }
    put(w, "  at ")
    put(w, loc)
    put(w, " in ")
    put(w, func)
    put(w, "\n")
    if len(cond) > 0 {
        put(w, "  condition: ")
        put(w, cond)
        put(w, "\n")
    }
    if len(caller) > 0 { called_from(w, caller, "") }
}

// "  in FUNCTION": the location of a trap without a site (after `location`).
pub in_func :: fn(w: *Writer, func: string) {
    put(w, "  in ")
    put(w, func)
    put(w, "\n")
}

// "  called from LOCATION[ in FUNCTION]" (a line of a call stack).
pub called_from :: fn(w: *Writer, loc: string, func: string) {
    put(w, "  called from ")
    put(w, loc)
    if len(func) > 0 {
        put(w, " in ")
        put(w, func)
    }
    put(w, "\n")
}

// ---- the messages (spec §17.3) ----------------------------------------------------------------

pub bounds :: fn(w: *Writer, i: u64, signed: bool, n: u64) {
    head(w, "bounds")
    put(w, "index ")
    put_num(w, i, signed)
    put(w, " out of range for length ")
    put_uint(w, n)
}

pub slice :: fn(w: *Writer, lo: i64, hi: i64, n: u64) {
    head(w, "bounds")
    put(w, "slice ")
    put_int(w, lo)
    put(w, "..")
    put_int(w, hi)
    put(w, " out of range for length ")
    put_uint(w, n)
}

pub string_boundary :: fn(w: *Writer, i: u64) {
    head(w, "string boundary")
    put(w, "index ")
    put_uint(w, i)
    put(w, " is not on a code point boundary")
}

// A failed generation check: a reference with generation gen whose
// header has generation hgen and flags (raw.FLAG_*).
pub stale :: fn(w: *Writer, gen: u32, hgen: u32, flags: u32) {
    if flags & raw.FLAG_POISON != 0 {
        head(w, "poison")
        put(w, "access through a poison reference")
        return
    }
    head(w, "stale")
    put(w, "reference expects generation ")
    put_uint(w, cast(u64, gen))
    if flags & raw.FLAG_STATIC != 0 {
        put(w, ", static header has generation ")
    } else if flags & raw.FLAG_FRAME != 0 {
        put(w, ", frame header has generation ")
    } else {
        put(w, ", heap header has generation ")
    }
    put_uint(w, cast(u64, hgen))
    if flags & raw.FLAG_FRAME != 0 {
        put(w, " (the local's frame has ended)")
    } else if hgen == raw.GEN_RETIRED && flags & raw.FLAG_STATIC == 0 {
        put(w, " (retired)")
    }
}

// A shift count n out of range for type ty.
pub shift :: fn(w: *Writer, n: u64, signed: bool, ty: string) {
    head(w, "shift")
    put(w, "shift count ")
    put_num(w, n, signed)
    put(w, " is out of range for ")
    put(w, ty)
}

// Why an integer cast fails.
pub CastFail :: enum { range; enum_value; scalar }

// A cast of integer v to type ty.
pub cast_int :: fn(w: *Writer, v: u64, signed: bool, why: CastFail, ty: string) {
    head(w, "cast")
    put_num(w, v, signed)
    switch why {
    case .range:
        put(w, " does not fit in ")
        put(w, ty)
    case .enum_value:
        put(w, " is not a value of enum ")
        put(w, ty)
    case .scalar: put(w, " is not a Unicode scalar value")
    }
}

// A cast of float x (of `bits` bits; nan: x is a NaN) to type ty.
pub cast_float :: fn(w: *Writer, x: f64, bits: int, nan: bool, ty: string) {
    head(w, "cast")
    if nan {
        put(w, "NaN cannot be converted to ")
    } else {
        put_float(w, x, bits)
        put(w, " is out of range for ")
    }
    put(w, ty)
}

// An `any` holding type `have` asserted to hold `want`.
pub any_type :: fn(w: *Writer, have: string, want: string) {
    head(w, "any type")
    put(w, "any holds ")
    put(w, have)
    put(w, ", not ")
    put(w, want)
}

pub frame_region :: fn(w: *Writer) {
    head(w, "frame region")
    put(w, "the frame region (64 MiB of boxes) is exhausted")
}

pub poison_call :: fn(w: *Writer) {
    head(w, "poison")
    put(w, "call of a poison function")
}

// main returned status, outside 0...255 (entry.main.run).
pub exit_code :: fn(w: *Writer, status: i64) {
    head(w, "exit code")
    put(w, "main returned ")
    put_int(w, status)
    put(w, ", outside 0...255")
}

// Why an allocator's free fails (mem.free.checks).
pub BadFree :: enum { static_data; local; foreign; double; interior }

// gen: the header's generation (double).
pub bad_free :: fn(w: *Writer, why: BadFree, gen: u32) {
    head(w, "bad free")
    switch why {
    case .static_data: put(w, "free of static data")
    case .local: put(w, "free of a reference to a local (frame header)")
    case .foreign: put(w, "free of a block this allocator did not allocate")
    case .double:
        put(w, "double free (header generation ")
        put_uint(w, cast(u64, gen))
        put(w, " is no longer live)")
    case .interior: put(w, "free of a reference that is not the start of its allocation")
    }
}

test "trap reports" {
    f: Fixed
    w := fixed_writer(&f)
    bounds(&w, 0 -% cast(u64, 1), true, 3)
    location(&w, "a.w:1:2", "main", "", "")
    expect(&f, "trap: bounds: index -1 out of range for length 3\n  at a.w:1:2 in main\n")
    head(&w, "assert")
    put(&w, "x")
    location(&w, "a.w:3:4", "f", "y > 0", "b.w:5:6")
    expect(&f, "trap: assert: x\n  at a.w:3:4 in f\n  condition: y > 0\n  called from b.w:5:6\n")
    stale(&w, 3, 4, 0)
    location(&w, "", "", "", "")
    expect(&f, "trap: stale: reference expects generation 3, heap header has generation 4\n")
    stale(&w, 1, raw.GEN_RETIRED, 0)
    expect(&f, "trap: stale: reference expects generation 1, heap header has generation 4294967295 (retired)")
    cast_int(&w, 300, false, .range, "u8")
    expect(&f, "trap: cast: 300 does not fit in u8")
    bad_free(&w, .double, 7)
    expect(&f, "trap: bad free: double free (header generation 7 is no longer live)")
}
