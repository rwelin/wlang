// rules: stmt.else.optional stmt.else.leaves stmt.else.order
// kind: run
// An else clause on an optional: the block runs on none and must leave
// (return, break, continue); on a value the payload is stored.
fmt :: import "std/fmt"

find :: fn(s: string, c: u8) -> ?int {
    for i in 0..len(s) {
        if s[i] == c { return i }
    }
    return none
}

split :: fn(s: string) -> (string, string) {
    at := find(s, ',') else { return s, "" }
    return s[..at], s[at + 1..]
}

main :: fn(sys: *System) -> int {
    w := sys.stdout
    a, b := split("left,right")
    _ = fmt.print(w, "[%] [%]\n", a, b)
    a, b = split("alone")
    _ = fmt.print(w, "[%] [%]\n", a, b)
    // assignment: the old value stays when the block leaves
    pos := -1
    words := [_]string.{ "x,y", "none", "p,q,r", "stop", "z," }
    for word in words {
        pos = find(word, ',') else {
            if word == "stop" { break }
            continue
        }
        _ = fmt.print(w, "% at %\n", word, pos)
    }
    _ = fmt.print(w, "last %\n", pos)
    return 0
}
