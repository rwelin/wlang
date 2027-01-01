check   :: import "std/check"
str     :: import "std/str"
testing :: import "std/testing"

VALUES  :: [_]int.{ 1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1 }
NUMERAL :: [_]string.{ "M", "CM", "D", "CD", "C", "XC", "L", "XL", "X", "IX", "V", "IV", "I" }

// n in Roman numerals, in memory from a; free it with str.free.
roman :: fn(a: *Allocator, n: int) -> (string, Error)
    requires n > 0 && n < 4000
{
    b := str.builder(a)
    rest := n
    for v, i in VALUES {
        while rest >= v {
            err := str.append(&b, NUMERAL[i])
            if err != ok {
                str.builder_release(&b)
                return _, err
            }
            rest -= v
        }
    }
    return str.finish(&b), ok
}

test "single numerals" (sys: *System) {
    s, err := roman(sys.alloc, 1000)
    assert(err == ok)
    defer str.free(sys.alloc, s)
    assert(s == "M")
}

// One check per row; a failing row is reported at its own line.
expect :: fn(a: *Allocator, n: int, want: string) {
    s, err := roman(a, n)
    @check.eq(err, ok)
    defer str.free(a, s)
    @check.eq(s, want)
}

test "subtractive forms" (sys: *System) {
    @check.table(expect,
        .{ sys.alloc, 4, "IV" },
        .{ sys.alloc, 9, "IX" },
        .{ sys.alloc, 14, "XIV" },
        .{ sys.alloc, 1994, "MCMXCIV" },
        .{ sys.alloc, 3999, "MMMCMXCIX" })
}

// Every allocation roman makes fails once: each failure must free what
// roman allocated, or the leak checker fails the test.
test "roman survives running out of memory" (sys: *System) {
    n := 0
    while true {
        f := testing.failing(sys.alloc, n)    // n allocations succeed, then they fail
        a := testing.failing_allocator(&f)
        s, err := roman(&a, 3888)             // MMMDCCCLXXXVIII: the longest numeral
        if err == ok {
            @check.eq(len(s), 15)
            str.free(&a, s)
            break
        }
        @check.eq(err, testing.OutOfMemory)
        n += 1
    }
    @check.eq(n, 1)          // roman made one allocation
}
