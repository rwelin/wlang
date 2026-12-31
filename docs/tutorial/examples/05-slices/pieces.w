fmt :: import "std/fmt"
str :: import "std/str"

main :: fn(sys: *System) -> int {
    out := sys.stdout
    // Iterators over the pieces of a string; each piece is a view.
    it := str.fields("  the quick   brown fox ")
    while w := str.fields_next(&it) {
        _ = fmt.print(out, "[%]", w)
    }
    _ = fmt.print(out, "\n")

    parts := str.split("a,b,,c", ",")
    while p := str.split_next(&parts) {
        _ = fmt.print(out, "<%>", p)
    }
    _ = fmt.print(out, "\n")

    key, value, found := str.cut("lang = W ", "=")
    _ = fmt.print(out, "% \"%\" \"%\"\n", found, str.trim(key), str.trim(value))
    _ = fmt.print(out, "% runes, ends with \"fox\": %\n",
                  str.rune_count("Grüße"), str.ends_with("brown fox", "fox"))
    return 0
}
