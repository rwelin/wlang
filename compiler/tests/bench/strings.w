// benchmark: string building, hashing and comparison
fmt :: import "std/fmt"
str :: import "std/str"
map :: import "std/map"
main :: fn(sys: *System) -> int {
    h: u64 = 0
    total := 0
    for round in 0..1000 {
        b := str.builder(sys.alloc)
        for i in 0..500 {
            if str.append(&b, "item-") != ok { return 1 }
            if str.append_int(&b, cast(i64, i * round)) != ok { return 1 }
            if str.append_rune(&b, ';') != ok { return 1 }
        }
        s := str.finish(&b)
        h = h ^ map.hash_string(0, s)
        total += len(s)
        if str.starts_with(s, "item-0;") { total += 1 }
        f := str.find(s, "item-499")
        if f != none { total += 1 }
        str.free(sys.alloc, s)
    }
    _ = fmt.print(sys.stdout, "% %\n", total, h)
    return 0
}
