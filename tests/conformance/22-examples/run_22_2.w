// rules: conf.impl.accept
// kind: run
// example: 22_2.w
// args: run_22_2.w
// spec 22.2 Reading a file, explicit errors (complete program)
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
    path := sys.args[1]
    data, err := fs.read_all(sys.fs, sys.alloc, path)
    if err != ok {
        return err
    }
    defer mem.free_slice(sys.alloc, data)
    return fmt.print(sys.stdout, "%: % lines\n", path, count_lines(data))
}

main :: fn(sys: *System) -> int {
    err := run(sys)
    if err == fs.NotFound {
        _ = io.write_str(sys.stderr, "no such file\n")
        return 2
    }
    if err != ok {
        _ = fmt.print(sys.stderr, "error: %\n", error_message(err))
        return 1
    }
    return 0
}
