bufio :: import "std/bufio"
fmt   :: import "std/fmt"

main :: fn(sys: *System) -> int {
    inbuf : [4096]u8
    outbuf : [4096]u8
    input := bufio.input(sys.stdin, inbuf[..])
    output := bufio.output(sys.stdout, outbuf[..])
    w := bufio.output_writer(&output)
    n := 0
    while true {
        line, err := bufio.read_line(&input)     // a view of inbuf
        if err == bufio.End { break }
        if err != ok {
            _ = fmt.print(sys.stderr, "numbered: %\n", error_message(err))
            return 1
        }
        n += 1
        // An error here sticks in output, and flush reports it.
        _ = fmt.print(&w, "% ", fmt.pad(3, n))
        _ = bufio.write(&output, line)
        _ = bufio.write_str(&output, "\n")
    }
    bufio.flush(&output) else err {
        _ = fmt.print(sys.stderr, "numbered: %\n", error_message(err))
        return 1
    }
    return 0
}
