// std/cli: command-line flags. A program describes its flags in a table
// of `Flag`s; `parse` reads the arguments, records in each flag how often
// it was given and its last value, and returns the operands; `given`,
// `text` and `int_value` read the table, and `usage` prints it. The
// syntax is POSIX's with long names: `-v`, `-abc` (several flags that
// take no value), `-o FILE` or `-oFILE`, `--out FILE` or `--out=FILE`;
// the first operand or `--` ends the flags, and `-` alone is an operand.
//
// Errors: `UnknownFlag`, `MissingValue` and `InvalidValue`, with a
// `Detail` naming the argument and the flag; `show` prints it.
core :: import "std/core"
str :: import "std/str"

// A sink of bytes (`usage`, `show`).
pub Writer :: core.Writer

// An argument names no flag of the table.
pub UnknownFlag  :: error "unknown flag"
// A flag that takes a value is the last argument.
pub MissingValue :: error "missing value"
// A flag's value is malformed, or a flag that takes none was given one.
pub InvalidValue :: error "invalid value"

// A flag: what the program accepts (set by the program) and what `parse`
// found (set by `parse`).
pub Flag :: struct {
    pub name:  string   // the long name: "out" for --out ("" for none)
    pub short: u8       // the short name: 'o' for -o (0 for none)
    pub value: string   // the value's name in `usage` ("FILE"); "" if the flag takes no value
    pub help:  string   // one line for `usage`
    pub count: int      // set by parse: how often the flag was given
    pub text:  string   // set by parse: its last value (a view into the arguments)
}

// What went wrong, and where (`show`).
pub Detail :: struct {
    pub arg:  string    // the argument (or for InvalidValue the value) as given
    pub flag: string    // the flag's long name, or "" (an unknown flag; a flag without one)
}

// Parses args (the arguments after the program name, `sys.args[1..]`):
// sets count and text of every flag of flags, and returns the operands,
// the arguments after the flags (a view into args).
//
// Errors: `UnknownFlag` (arg: the argument), `MissingValue` (arg and
// flag: the flag's), `InvalidValue` for a value given to a flag that
// takes none (arg: the value). Pure.
pub parse :: fn(flags: []Flag, args: []string) -> ([]string, Error(Detail)) {
    for i in 0..len(flags) {
        flags[i].count = 0
        flags[i].text = ""
    }
    i := 0
    while i < len(args) {
        a := args[i]
        if a == "--" { return args[i + 1..], ok }
        if len(a) < 2 || a[0] != '-' { return args[i..], ok }
        if a[1] == '-' {
            name, value, has := str.cut(a[2..], "=")
            k := find_long(flags, name)
            if k < 0 { return _, UnknownFlag, Detail.{ arg = a } }
            f := &flags[k]
            if len(f.value) == 0 {
                if has { return _, InvalidValue, Detail.{ arg = value, flag = f.name } }
            } else if !has {
                if i + 1 >= len(args) { return _, MissingValue, Detail.{ arg = a, flag = f.name } }
                i += 1
                value = args[i]
            }
            f.count += 1
            f.text = value
        } else {
            j := 1
            while j < len(a) {
                k := find_short(flags, a[j])
                if k < 0 { return _, UnknownFlag, Detail.{ arg = a } }
                f := &flags[k]
                f.count += 1
                if len(f.value) > 0 {
                    if j + 1 < len(a) {
                        f.text = a[j + 1..]
                    } else if i + 1 < len(args) {
                        i += 1
                        f.text = args[i]
                    } else {
                        return _, MissingValue, Detail.{ arg = a, flag = f.name }
                    }
                    break
                }
                j += 1
            }
        }
        i += 1
    }
    return args[len(args)..], ok
}

find_long :: fn(flags: []Flag, name: string) -> int {
    if len(name) == 0 { return -1 }
    for f, i in flags {
        if f.name == name { return i }
    }
    return -1
}

find_short :: fn(flags: []Flag, c: u8) -> int {
    for f, i in flags {
        if f.short != 0 && f.short == c { return i }
    }
    return -1
}

// The index of the flag named name (its long name, or its short name as
// a one-byte string); -1 if none.
//
// Pure.
pub index :: fn(flags: []Flag, name: string) -> int {
    k := find_long(flags, name)
    if k < 0 && len(name) == 1 { k = find_short(flags, name[0]) }
    return k
}

// Returns whether the flag name (long, or short as a one-byte string) was
// given.
//
// Pure.
pub given :: fn(flags: []Flag, name: string) -> bool
    requires index(flags, name) >= 0
{
    return flags[index(flags, name)].count > 0
}

// Returns the last value of the flag name, or dflt if it was not given.
//
// The result is a view into the arguments (or dflt). Pure.
pub text :: fn(flags: []Flag, name: string, dflt: string) -> string
    requires index(flags, name) >= 0
{
    f := flags[index(flags, name)]
    if f.count == 0 { return dflt }
    return f.text
}

// Returns the last value of the flag name as a decimal integer (with an
// optional sign), or dflt if it was not given.
//
// Errors: `InvalidValue` (arg: the value; flag: the flag's long name) if
// the value is not such an integer or is outside `i64`. Pure.
pub int_value :: fn(flags: []Flag, name: string, dflt: i64) -> (i64, Error(Detail))
    requires index(flags, name) >= 0
{
    f := flags[index(flags, name)]
    if f.count == 0 { return dflt, ok }
    v, err := str.parse_int(f.text, 10)
    if err != ok { return 0, InvalidValue, Detail.{ arg = f.text, flag = f.name } }
    return v, ok
}

// Writes one line per flag to w: two spaces, `-s, --name VALUE` (the
// names it has), padded to a common column, two spaces and its help.
//
// Errors: the writer's.
pub usage :: fn(w: *Writer, flags: []Flag) -> Error {
    width := 0
    for f in flags { width = max(width, names_len(f)) }
    for f in flags {
        e := w.write_str(w.data, "  ")
        if e == ok && f.short != 0 {
            sb := [2]u8.{ '-', f.short }
            e = w.write(w.data, sb[..])
            if e == ok && len(f.name) > 0 { e = w.write_str(w.data, ", ") }
        }
        if e == ok && len(f.name) > 0 {
            e = w.write_str(w.data, "--")
            if e == ok { e = w.write_str(w.data, f.name) }
        }
        if e == ok && len(f.value) > 0 {
            e = w.write_str(w.data, " ")
            if e == ok { e = w.write_str(w.data, f.value) }
        }
        for k in names_len(f)..width + 2 {
            if e == ok { e = w.write_str(w.data, " ") }
        }
        if e == ok { e = w.write_str(w.data, f.help) }
        if e == ok { e = w.write_str(w.data, "\n") }
        if e != ok { return e }
    }
    return ok
}

// The width of `-s, --name VALUE` for f.
names_len :: fn(f: Flag) -> int {
    n := 0
    if f.short != 0 { n += 2 }
    if f.short != 0 && len(f.name) > 0 { n += 2 }
    if len(f.name) > 0 { n += 2 + len(f.name) }
    if len(f.value) > 0 { n += 1 + len(f.value) }
    return n
}

// Writes err and its detail to w: "--FLAG: MSG" when d names a flag
// (for InvalidValue followed by " 'VALUE'"), else "ARG: MSG", for example
// "-x: unknown flag".
//
// No newline is written. Errors: the writer's.
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error {
    e := ok
    if len(d.flag) > 0 {
        e = w.write_str(w.data, "--")
        if e == ok { e = w.write_str(w.data, d.flag) }
    } else {
        e = w.write_str(w.data, d.arg)
    }
    if e == ok { e = w.write_str(w.data, ": ") }
    if e == ok { e = w.write_str(w.data, error_message(err)) }
    if e == ok && err == InvalidValue && len(d.flag) > 0 {
        e = w.write_str(w.data, " '")
        if e == ok { e = w.write_str(w.data, d.arg) }
        if e == ok { e = w.write_str(w.data, "'") }
    }
    return e
}
