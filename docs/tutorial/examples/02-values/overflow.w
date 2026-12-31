fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    h : u8 = 250
    h = h +% 10                       // wrapping, on purpose: 4
    v, fits := add_checked(h, 255)     // 259 does not fit: v=3, fits=false
    _ = fmt.print(sys.stdout, "h=% v=% fits=%\n", h, v, fits)

    level : u8 = 200
    for i in 0..10 {
        level += 10                   // traps when level passes 255
        _ = fmt.print(sys.stdout, "level %\n", level)
    }
    return 0
}
