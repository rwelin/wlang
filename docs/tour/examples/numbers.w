fmt :: import "std/fmt"
str :: import "std/str"

main :: fn(sys: *System) -> int {
    total := 0.0
    for arg in sys.args[1..] {
        x, err, d := str.parse_float(arg)
        if err != ok {
            _ = fmt.print(sys.stderr, "%: ", fmt.quoted(arg))
            _ = str.show(sys.stderr, err, d)
            _ = fmt.print(sys.stderr, "\n")
            continue
        }
        total += x
        _ = fmt.print(sys.stdout, "% %\n", fmt.pad(-12, arg), fmt.pad(10, fmt.fixed(x, 3)))
    }
    line, err := fmt.sprint(sys.alloc, "total %, bits %", fmt.fixed(total, 2), fmt.hex(bitcast(u64, total)))
    if err != ok { return 1 }
    defer str.free(sys.alloc, line)
    _ = fmt.print(sys.stdout, "%\n", line)
    return 0
}
