// spec 22.2 Reading a file, explicit errors [v0] (extracted verbatim)
io  :: import "std/io"
fs  :: import "std/fs"
mem :: import "std/mem"
fmt :: import "std/fmt"

pub Usage :: error "usage: lines <file>"

count_lines :: fn(data: []u8) -> (n: int)
    ensures n >= 0 && n <= len(data)
{
    count := 0
    for b in data {
        if b == '\n' {
            count += 1
        }
    }
    return count
}

run :: fn(sys: *System) -> Error {
    if len(sys.args) != 2 {
        return Usage
    }
    data, err := fs.read_all(sys.fs, sys.alloc, sys.args[1])
    if err != ok {
        return err
    }
    defer mem.free_slice(sys.alloc, data)

    err = fmt.write_int(sys.stdout, count_lines(data))
    if err != ok { return err }
    return io.write_str(sys.stdout, " lines\n")
}

main :: fn(sys: *System) -> int {
    err := run(sys)
    if err == fs.NotFound {
        _ = io.write_str(sys.stderr, "no such file\n")
        return 2
    }
    if err != ok {
        _ = io.write_str(sys.stderr, error_message(err))
        _ = io.write_str(sys.stderr, "\n")
        return 1
    }
    return 0
}
