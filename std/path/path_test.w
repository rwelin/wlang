// The tests of std/path.

test "base, dir, ext, is_abs" {
    assert(base("a/b.w") == "b.w" && base("a/b/") == "b" && base("/") == "/" && base("") == "." && base("x") == "x")
    assert(base("//") == "/" && base("/a") == "a")
    assert(dir("a/b/c") == "a/b" && dir("a") == "." && dir("/a") == "/" && dir("a//b/") == "a" && dir("") == ".")
    assert(dir("/") == "/" && dir("//a") == "/" && dir("a/") == ".")
    assert(ext("a/b.tar.gz") == ".gz" && ext("a.d/b") == "" && ext(".bashrc") == ".bashrc" && ext("x.") == ".")
    assert(is_abs("/x") && !is_abs("x") && !is_abs(""))
}

// Fails unless clean(p) is want.
cleans :: fn(a: *Allocator, p: string, want: string) {
    c, err := clean(a, p)
    if err != ok || c != want { panic("clean(%) = %, want %", p, c, want) }
    str.free(a, c)
}

test "clean" (sys: *System) {
    a := sys.alloc
    cleans(a, "", ".")
    cleans(a, "a//b/./../c/", "a/c")
    cleans(a, "/../x", "/x")
    cleans(a, "../../a/..", "../..")
    cleans(a, "a/..", ".")
    cleans(a, "./", ".")
    cleans(a, "/", "/")
    cleans(a, "//a//", "/a")
    cleans(a, "a/b/../../..", "..")
    cleans(a, "/a/b/../../..", "/")
    cleans(a, "abc/def/ghi", "abc/def/ghi")
    cleans(a, "é/./ü", "é/ü")
}

test "join" (sys: *System) {
    j, err := join(sys.alloc, "a", "../b", "c/")
    assert(err == ok && j == "b/c")
    str.free(sys.alloc, j)
    j, err = join(sys.alloc, "/usr", "", "lib")
    assert(err == ok && j == "/usr/lib")
    str.free(sys.alloc, j)
    j, err = join(sys.alloc, "", "")
    assert(err == ok && j == "")
}

// Fails unless match(pattern, name) is want.
matches :: fn(pattern: string, name: string, want: bool) {
    m, err := match(pattern, name)
    if err != ok || m != want { panic("match(%, %) = % %", pattern, name, m, err) }
}

test "match" {
    matches("*.w", "main.w", true)
    matches("*.w", "dir/main.w", false)
    matches("*/*.w", "dir/main.w", true)
    matches("a*b*c", "aXbYbZc", true)
    matches("a*b*c", "aXbYbZ", false)
    matches("?", "é", true)
    matches("??", "é", false)
    matches("[a-c]x", "bx", true)
    matches("[^a-c]x", "bx", false)
    matches("[^a-c]x", "dx", true)
    matches("[]]", "]", true)
    matches("[a\\]]", "]", true)
    matches("\\*", "*", true)
    matches("\\*", "a", false)
    matches("*", "", true)
    matches("", "", true)
    matches("", "a", false)
    matches("a*", "a/b", false)
    matches("*a*/c", "aXa/c", true)
    matches("[α-ω]", "λ", true)
    _, err, d := match("[ab", "a")
    assert(err == InvalidData && d.offset == 0)
    _, err, d = match("x\\", "zzz")
    assert(err == InvalidData && d.offset == 1)
}

test "show" (sys: *System) {
    b := str.builder(sys.alloc)
    w := str.builder_writer(&b)
    e := show(&w, InvalidData, Detail.{ offset = 7 })
    assert(e == ok)
    s := str.finish(&b)
    defer str.free(sys.alloc, s)
    assert(s == "pattern byte 7: invalid data")
}
