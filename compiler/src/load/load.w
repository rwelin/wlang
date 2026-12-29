// load: finding the files of a program (spec §11.1).
//
// Milestone 6a loads the root module only: `find_root` resolves the
// program argument of the driver (a directory, or a single `.w` file,
// mod.root.file) to the project directory and the root module's files in
// byte-wise sorted name order, with their display paths (diag.loc.path).
// 6b adds imports: resolving `import "…"` paths against the packages
// (`std` and the project, mod.import.resolve) and loading every reachable
// module once.
fs  :: import "std/fs"
str :: import "std/str"
vec :: import "vec"

pub FileRef :: struct {
    pub path:    string     // OS path, for reading
    pub display: string     // display path, for diagnostics
}

pub Root :: struct {
    pub project: string             // the project directory ("." if none)
    pub files:   vec.Vec(FileRef)   // the root module's files, sorted
    pub single:  bool               // the program is a single file
}

pub NoFiles :: error "the directory contains no .w files"

ends_with :: fn(s: string, suffix: string) -> bool {
    if len(suffix) > len(s) { return false }
    return s[len(s) - len(suffix)..] == suffix
}

// The directory part of path p ("." if none) and the file name.
split_path :: fn(p: string) -> (dir: string, base: string) {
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
    names, err := fs.list_dir(f, a, dir)
    if err != ok { return r, err }
    defer fs.free_list(a, names)
    // the .w files, sorted byte-wise (insertion sort: directories are small)
    ws: vec.Vec(string)
    defer vec.free(&ws, a)
    for nm in names {
        if !ends_with(nm, ".w") || nm == "." || nm == ".." { continue }
        vec.push(&ws, a, nm)
        j := ws.n - 1
        while j > 0 && str.compare(ws.items[j - 1], ws.items[j]) > 0 {
            t := ws.items[j]
            ws.items[j] = ws.items[j - 1]
            ws.items[j - 1] = t
            j -= 1
        }
    }
    if ws.n == 0 { return r, NoFiles }
    r.project = clone(a, dir)
    for i in 0..ws.n {
        nm := ws.items[i]
        vec.push(&r.files, a, FileRef.{ path = join(a, dir, nm), display = clone(a, nm) })
    }
    return r, ok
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
