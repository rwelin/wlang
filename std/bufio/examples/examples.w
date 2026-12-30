// The examples of std/bufio, shown in its reference (std/STYLE.md §11).
bufio :: import "std/bufio"
io    :: import "std/io"

test "example: bufio" {
    text := [12]u8.{ 'o', 'n', 'e', '\n', 't', 'w', 'o', '\r', '\n', 's', 'i', 'x' }
    src := io.BytesReader.{ b = text[..] }
    r := io.bytes_reader(&src)
    storage: [4096]u8
    inp := bufio.input(&r, storage[..])
    lines := 0
    while true {
        line, err := bufio.read_line(&inp)
        if err == bufio.End { break }
        assert(err == ok && len(line) == 3)
        lines += 1
    }
    assert(lines == 3)
}

test "example: bufio.output" (sys: *System) {
    storage: [4096]u8
    out := bufio.output(sys.stdout, storage[..])
    for i in 0..3 {
        _ = bufio.write_str(&out, "")      // small writes cost no system call each
    }
    err := bufio.flush(&out)            // one write, and the first error of all
    assert(err == ok)
}
