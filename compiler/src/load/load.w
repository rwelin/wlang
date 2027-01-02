// load: finding, reading, lexing and parsing the files of a program
// (spec §11.1, §11.2).
//
// `find_root` resolves the program argument of the driver (a directory, or
// a single `.w` file, mod.root.file) to the project directory and the root
// module's files in byte-wise sorted name order.  `load` then builds the
// module graph: it reads, lexes and parses each module's files and follows
// the imports of every file (the module-scope constants whose whole
// initialiser is `import "…"` without a type, mod.import.where), resolving
// paths against the packages (`std` and the project, mod.import.resolve).
// Each module is loaded once, whatever the number of importers; cycles are
// fine (mod.import.cycles).  `std/core` is always loaded: the universe
// aliases `System` and `Allocator` name its types (core.system.def).
//
// The loader does no checking beyond the import paths: the outcome of each
// import declaration (its target module, or E0318/E0319/E0320) is recorded
// in `Program.imports` for the checker, which reports it as an error of the
// declaration's unit.  Lexical and syntax errors stay in the files.
fs     :: import "std/fs"
core   :: import "std/core"
sort   :: import "std/sort"
str    :: import "std/str"
vec    :: import "vec"
intern :: import "intern"
source :: import "source"
lex    :: import "lex"
parse  :: import "parse"
ast    :: import "ast"

pub FileRef :: struct {
    pub path:    string     // OS path, for reading
    pub display: string     // display path, for diagnostics
}

pub Root :: struct {
    pub project: string             // the project directory ("." if none)
    pub files:   vec.Vec(FileRef)   // the root module's files, sorted
    pub single:  bool               // the program is a single file
    pub runtime: bool               // also load std/rt (the runtime of the compiled targets)
    pub lint_add: string            // --lint-add=EXPR ("": none)
}

pub NoFiles :: error "the directory contains no .w files"

// The detail of a load error (spec §10.5): the file or module directory
// (its display path) and the failed operation (fs.path is "").
pub Detail :: struct {
    pub file: string
    pub fs:   fs.Detail
}

detail :: fn(file: string, d: fs.Detail) -> Detail {
    return Detail.{ file = file, fs = fs.Detail.{ op = d.op, os = d.os } }
}

// One module (a directory, mod.dir.files).
pub Module :: struct {
    pub path:  string   // canonical module path (mod.path.canonical): main, a/b, std/str
    pub std:   bool     // part of the std package
    pub first: int      // its files are files[first .. first + count]
    pub count: int
}

// One source file of the program after lexing and parsing.
pub File :: struct {
    pub src:    source.Source
    pub module: int
    pub lexed:  lex.Lexed
    pub parsed: parse.Parsed
    pub ok:     bool        // lexed and parsed without error
}

// The outcome of one import declaration.
pub Import :: struct {
    pub file:   int
    pub node:   u32     // the const_decl node
    pub module: int     // target module, -1 if the path did not resolve
    pub code:   int     // 0, or E0318 / E0319 / E0320 (at the path STRING)
}

pub Program :: struct {
    pub project:  string
    pub std_root: string
    pub single:   bool
    pub modules:  vec.Vec(Module)   // modules[0] is the root module
    pub files:    vec.Vec(File)
    pub imports:  vec.Vec(Import)
    pub core:     int               // the std/core module (-1 if missing)
    pub rt_first: int               // modules[rt_first ..] are loaded only for the runtime (std/rt),
                                    // not part of the program (generic.any.ids); -1: none
    pub lint_add: int               // the file of --lint-add's expression, in the root module (-1: none)
    pub lint_first: int             // modules[lint_first ..] are loaded only for --lint-add (-1: none)
    pub bytes:    int               // total source bytes
    pub t_lex:    i64               // nanoseconds spent lexing and parsing
    pub t_parse:  i64
}

ends_with :: fn(s: string, suffix: string) -> bool {
    if len(suffix) > len(s) { return false }
    return s[len(s) - len(suffix)..] == suffix
}

// The directory part of path p ("." if none) and the file name.
pub split_path :: fn(p: string) -> (dir: string, base: string) {
    i := len(p)
    while i > 0 && p[i - 1] != '/' { i -= 1 }
    if i == 0 { return ".", p }
    if i == 1 { return "/", p[1..] }
    return p[..i - 1], p[i..]
}

// "dir/name" (or just name if dir is ".").
pub join :: fn(a: *Allocator, dir: string, name: string) -> string {
    if dir == "." { return clone(a, name) }
    b := str.builder(a)
    e1 := str.append(&b, dir)
    e2 := ok
    if !ends_with(dir, "/") { e2 = str.append(&b, "/") }
    e3 := str.append(&b, name)
    if e1 != ok || e2 != ok || e3 != ok { panic("out of memory") }
    return str.finish(&b)
}

clone :: fn(a: *Allocator, s: string) -> string {
    c, err := str.clone(a, s)
    if err != ok { panic("out of memory") }
    return c
}

// The .w file names of directory dir, sorted byte-wise; NoFiles if none.
list_w_files :: fn(f: *fs.Fs, a: *Allocator, dir: string) -> (vec.Vec(string), Error(fs.Detail)) {
    ws: vec.Vec(string)
    names := fs.list_dir(f, a, dir) else return
    defer fs.free_list(a, names)
    for nm in names {
        if !ends_with(nm, ".w") || nm == "." || nm == ".." { continue }
        vec.push(&ws, a, clone(a, nm))
    }
    sort.sort(vec.view(&ws), sort.less_string)
    if ws.n == 0 { return ws, NoFiles }
    return ws, ok
}

// Resolves the driver's program argument.  Strings are allocated from a.
pub find_root :: fn(f: *fs.Fs, a: *Allocator, prog: string) -> (Root, Error) {
    r := Root.{}
    if ends_with(prog, ".w") {
        dir, base := split_path(prog)
        r.project = clone(a, dir)
        r.single = true
        vec.push(&r.files, a, FileRef.{ path = clone(a, prog), display = clone(a, base) })
        return r, ok
    }
    dir := prog
    while len(dir) > 1 && ends_with(dir, "/") { dir = dir[..len(dir) - 1] }
    ws, err := list_w_files(f, a, dir)
    defer vec.free(&ws, a)
    if err != ok { return r, err }
    r.project = clone(a, dir)
    for i in 0..ws.n {
        nm := ws.items[i]
        vec.push(&r.files, a, FileRef.{ path = join(a, dir, nm), display = nm })
    }
    return r, ok
}

// Is p a valid import path (mod.import.path): segments of [a-z0-9_]+
// separated by '/'?
pub valid_path :: fn(p: string) -> bool {
    if len(p) == 0 { return false }
    seg := 0
    for i in 0..len(p) {
        c := p[i]
        if c == '/' {
            if seg == 0 { return false }
            seg = 0
        } else if (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' {
            seg += 1
        } else {
            return false
        }
    }
    return seg > 0
}

Loader :: struct {
    p:     *Program
    fs:    *fs.Fs
    a:     *Allocator       // long-lived data (sources, tokens, trees)
    ma:    *Allocator       // strings (paths, messages)
    names: *intern.Interner
    clock: *core.Clock
}

// Loads the program whose root module is r: every module reachable through
// imports, and std/core (with follow; otherwise the root module only).  Read errors are returned (fatal for the driver).
pub load :: fn(r: *Root, std_root: string, follow: bool, f: *fs.Fs, names: *intern.Interner, clock: *core.Clock,
               a: *Allocator, ma: *Allocator) -> (Program, Error(Detail)) {
    p := Program.{ project = r.project, std_root = std_root, single = r.single, core = -1, rt_first = -1, lint_add = -1, lint_first = -1 }
    ld := Loader.{ p = &p, fs = f, a = a, ma = ma, names = names, clock = clock }
    vec.push(&p.modules, a, Module.{ path = "main", first = 0, count = r.files.n })
    for i in 0..r.files.n {
        err, d := add_file(&ld, 0, r.files.items[i].path, r.files.items[i].display)
        if err != ok { return p, err, d }
    }
    if r.lint_add != "" {
        add_lint_add(&ld, r.lint_add)
        p.modules.items[0].count += 1
    }
    if !follow { return p, ok }
    // the root module first, then the imported modules breadth-first, then
    // std/core and its imports, then (compiled targets) the runtime std/rt
    // and the modules only it imports, then the std modules only
    // --lint-add's expression needs and their imports; the file list grows
    // as modules are added
    fi := 0
    stage := 0
    while true {
        while fi < p.files.n {
            err, d := scan_imports(&ld, fi)
            if err != ok { return p, err, d }
            fi += 1
        }
        stage += 1
        if stage == 1 {
            m, err, d := find_module(&ld, "std/core")
            if err != ok { return p, err, d }
            p.core = m
        } else if stage == 2 && r.runtime {
            p.rt_first = p.modules.n
            _, rerr, rd := find_module(&ld, "std/rt")
            if rerr != ok { return p, rerr, rd }
        } else if stage <= 3 && p.lint_add >= 0 {
            // last, so that the modules only --lint-add needs are not
            // part of the program (in_runtime)
            stage = 3
            p.lint_first = p.modules.n
            lerr, lde := lint_add_modules(&ld)
            if lerr != ok { return p, lerr, lde }
        } else {
            break
        }
    }
    return p, ok
}

// Is module m outside the program (mod.program): loaded only for the
// runtime (Program.rt_first) or only for --lint-add's expression
// (Program.lint_first, lint.add.scope)? Their types and errors are
// numbered after the program's (generic.any.ids, lint.no_effect).
pub in_runtime :: fn(p: *Program, m: int) -> bool {
    return p.rt_first >= 0 && m >= p.rt_first || p.lint_first >= 0 && m >= p.lint_first
}

pub release :: fn(p: *Program, a: *Allocator) {
    for i in 0..p.files.n {
        f := &p.files.items[i]
        lex.release(&f.lexed, a)
        parse.release(&f.parsed, a)
        source.release(&f.src, a)
        if len(f.src.bytes) > 0 { vec.free_slice(a, f.src.bytes) }
    }
    vec.free(&p.files, a)
    vec.free(&p.modules, a)
    vec.free(&p.imports, a)
}

// Reads, lexes and parses one file of module m.
add_file :: fn(ld: *Loader, m: int, path: string, display: string) -> Error(Detail) {
    a := ld.a
    bytes, err, d := fs.read_all(ld.fs, a, path)
    if err != ok { return err, detail(display, d) }
    ld.p.bytes += len(bytes)
    f := File.{ src = source.make(path, display, bytes), module = m }
    t0 := time_ns(ld)
    f.lexed = lex.lex(bytes, ld.names, a)
    t1 := time_ns(ld)
    ld.p.t_lex += t1 - t0
    if f.lexed.err_code == 0 {
        f.parsed = parse.parse(&f.lexed, ld.names, a, ld.ma)
        ld.p.t_parse += time_ns(ld) - t1
        f.ok = f.parsed.err_code == 0
    }
    vec.push(&ld.p.files, a, f)
    return ok
}

// The file of --lint-add=EXPR (spec lint.add): a file of the root module
// whose display path is `--lint-add`, whose text is EXPR and whose one item
// is a `#lint` of it (parse.parse_lint_add).
add_lint_add :: fn(ld: *Loader, text: string) {
    a := ld.a
    bytes := vec.make(u8, a, len(text))
    for i in 0..len(text) { bytes[i] = text[i] }
    ld.p.bytes += len(bytes)
    f := File.{ src = source.make("", "--lint-add", bytes), module = 0 }
    f.lexed = lex.lex(bytes, ld.names, a)
    if f.lexed.err_code == 0 {
        f.parsed = parse.parse_lint_add(&f.lexed, ld.names, a, ld.ma)
        f.ok = f.parsed.err_code == 0
    }
    ld.p.lint_add = ld.p.files.n
    vec.push(&ld.p.files, a, f)
}

// The std modules that --lint-add's expression may name without an import
// (lint.add.scope): std/lint, and std/N for each name N that the
// expression selects from (`N.x`), where such a module exists.
lint_add_modules :: fn(ld: *Loader) -> Error(Detail) {
    _ = find_module(ld, "std/lint") else return
    f := &ld.p.files.items[ld.p.lint_add]
    if f.lexed.err_code != 0 { return ok }
    ts := f.lexed.toks.items[..f.lexed.toks.n]
    for i in 0..len(ts) - 1 {
        if ts[i].kind != .ident || ts[i + 1].kind != .dot || i > 0 && ts[i - 1].kind == .dot { continue }
        path := join(ld.ma, "std", intern.name(ld.names, ts[i].aux))
        if valid_path(path) { _ = find_module(ld, path) else return }
    }
    return ok
}

time_ns :: fn(ld: *Loader) -> i64 { return ld.clock.monotonic(ld.clock.data) }

// Follows the import declarations of file fi.
scan_imports :: fn(ld: *Loader, fi: int) -> Error(Detail) {
    f := &ld.p.files.items[fi]
    if f.lexed.err_code != 0 { return ok }
    m := f.module
    t := &f.parsed.tree
    if t.root == 0 { return ok }
    decls := t.nodes.items[t.root].a
    for i in 0..ast.list_len(t, decls) {
        f2 := &ld.p.files.items[fi]     // (the file table may have grown)
        t2 := &f2.parsed.tree
        d := ast.list_at(t2, decls, i)
        node := t2.nodes.items[d]
        if node.kind != .const_decl || node.a != 0 || node.b == 0 { continue }
        v := t2.nodes.items[node.b]
        if v.kind != .import_expr { continue }
        path := lex.string_value(&f2.lexed, v.a)
        imp := Import.{ file = fi, node = d, module = -1 }
        if !valid_path(path) || path == "main" {
            imp.code = 318      // mod.import.path, mod.import.main
        } else {
            target := find_module(ld, path) else return
            if target < 0 {
                imp.code = 319
            } else if target == m {
                imp.code = 320
            } else {
                imp.module = target
            }
        }
        vec.push(&ld.p.imports, ld.a, imp)
    }
    return ok
}

// The module of import path `path` (valid syntax), loading it if needed;
// -1 if the path names no directory with a .w file.  Other failures to
// list the directory are errors.
find_module :: fn(ld: *Loader, path: string) -> (int, Error(Detail)) {
    p := ld.p
    is_std := path == "std" || (len(path) > 4 && path[..4] == "std/")
    canon := path
    for i in 0..p.modules.n {
        if p.modules.items[i].path == canon && i != 0 { return i, ok }
    }
    // the root module is "main" (a project path "main" is a subdirectory)
    dir := ""
    if is_std {
        if path == "std" { return -1, ok }
        dir = join(ld.ma, p.std_root, path[4..])
    } else {
        dir = join(ld.ma, p.project, path)
    }
    ws, err, d := list_w_files(ld.fs, ld.ma, dir)
    defer vec.free(&ws, ld.ma)
    if err == NoFiles || err == fs.NotFound || err == core.NotDirectory { return -1, ok }
    if err != ok { return -1, err, detail(canon, d) }
    m := p.modules.n
    vec.push(&p.modules, ld.a, Module.{ path = clone(ld.ma, canon), std = is_std,
        first = p.files.n, count = ws.n })
    for i in 0..ws.n {
        nm := ws.items[i]
        // display path (diag.loc.path): relative to the project; std/… for std
        display := join(ld.ma, canon, nm)
        err2, d2 := add_file(ld, m, join(ld.ma, dir, nm), display)
        if err2 != ok { return -1, err2, d2 }
    }
    return m, ok
}

test "split and join paths" (sys: *System) {
    d, b := split_path("a/b/c.w")
    assert(d == "a/b" && b == "c.w")
    d, b = split_path("c.w")
    assert(d == "." && b == "c.w")
    d, b = split_path("/c.w")
    assert(d == "/" && b == "c.w")
    j := join(sys.alloc, "x", "y.w")
    assert(j == "x/y.w")
    str.free(sys.alloc, j)
    j = join(sys.alloc, ".", "y.w")
    assert(j == "y.w")
    str.free(sys.alloc, j)
}

test "import paths" {
    assert(valid_path("std/str") && valid_path("a") && valid_path("a_1/b2"))
    assert(!valid_path("") && !valid_path("/a") && !valid_path("a/") && !valid_path("a//b"))
    assert(!valid_path("A") && !valid_path("a-b") && !valid_path("./a"))
}
