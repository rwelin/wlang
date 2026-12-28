// rules: type.string.slice
// kind: trap
main :: fn(sys: *System) -> int {
    s := "aé€"
    lo := 1
    hi := 4
    t := s[lo..hi]
    return len(t)
}
