fmt :: import "std/fmt"

// True if s reads the same backwards, byte by byte (so for ASCII text).
is_palindrome :: fn(s: string) -> bool {
    n := len(s)
    for i in 0..n / 2 {
        if s[i] != s[n - 1 - i] { return false }
    }
    return true
}

main :: fn(sys: *System) -> int {
    words := [_]string.{ "level", "W", "", "slices", "abba" }
    for w in words {
        _ = fmt.print(sys.stdout, "\"%\": %\n", w, is_palindrome(w))
    }
    return 0
}
