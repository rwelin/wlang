// rules: test.system
// kind: test
// the test System's random is splitmix64 from 0, restarted for each test
first :: fn(sys: *System) -> u64 {
    b: [16]u8
    err := sys.random.fill(sys.random.data, b[..])
    assert(err == ok)
    x: u64 = 0
    for i in 0..8 { x |= cast(u64, b[8 + i]) << cast(u64, 8 * i) }
    return x
}
test "second output" (sys: *System) {
    x := first(sys)
    assert(x == 0x6E78_9E6A_A1B9_65F4)
}
test "again, restarted" (sys: *System) {
    x := first(sys)
    assert(x == 0x6E78_9E6A_A1B9_65F4)
}
