// The examples of std/path, shown in its reference (std/STYLE.md §11).
path :: import "std/path"
str  :: import "std/str"

test "example: path" {
    p := "src/lib/parse.w"
    assert(path.dir(p) == "src/lib" && path.base(p) == "parse.w" && path.ext(p) == ".w")
}

test "example: path.join" (sys: *System) {
    j, err := path.join(sys.alloc, "/usr", "lib/", "../share")
    assert(err == ok)
    defer str.free(sys.alloc, j)
    assert(j == "/usr/share")
}

test "example: path.match" {
    m, err := path.match("*_test.w", "str_test.w")
    assert(err == ok && m)
    _, err, d := path.match("[a-", "x")
    assert(err == path.InvalidData && d.offset == 0)
}
