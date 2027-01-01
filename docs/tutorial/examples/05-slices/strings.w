fmt :: import "std/fmt"
str :: import "std/str"

main :: fn(sys: *System) -> int {
    out := sys.stdout
    s := "Grüße, W"
    runes := 0
    for c in s {
        runes += 1
    }
    _ = fmt.print(out, "% bytes, % runes\n", len(s), runes)
    for c, i in s[0..6] {
        _ = fmt.print(out, "% at byte %\n", c, i)
    }
    _ = fmt.print(out, "s[0] is the byte %\n", s[0])

    if at := str.find(s, ", ") {
        _ = fmt.print(out, "before the comma: \"%\"\n", s[..at])
    }
    _ = fmt.print(out, "equal: %, starts with \"Gr\": %\n", s == "Grüße, W", str.starts_with(s, "Gr"))

    // Strings are immutable; build new ones with a str.Builder.
    // (The appends can fail with OutOfMemory; this example ignores it.)
    b := str.builder(sys.alloc)
    for i in 0..3 {
        if i > 0 {
            _ = str.append(&b, ", ")
        }
        _ = fmt.append(&b, "item %", i + 1)
    }
    joined := str.finish(&b)
    defer str.free(sys.alloc, joined)
    _ = fmt.print(out, "% (% bytes)\n", joined, len(joined))
    return 0
}
