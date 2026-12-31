// The tests of std/random (std/STYLE.md §12).

test "splitmix64 and xoshiro256** known values" {
    g := gen(0)
    assert(g.s[0] == 0xE220_A839_7B1D_CDAF && g.s[3] == 0xF88B_B8A8_724C_81EC)
    want := [3]u64.{ 0x99EC_5F36_CB75_F2B4, 0xBF6E_1F78_4956_452A, 0x1A5F_849D_4933_E6E0 }
    for x in want {
        y := next(&g)
        assert(y == x)
    }
    h := gen(42)
    a := next(&h)
    b := next(&h)
    assert(a == 0x1578_0B2E_0C2E_C716 && b == 0x6104_D986_6D11_3A7E)
}

test "the zero value is gen(0)" {
    z: Gen
    g := gen(0)
    for i in 0..5 {
        a := next(&z)
        b := next(&g)
        assert(a == b)
    }
}

test "below, range and float01 stay in range" {
    g := gen(1)
    seen: [6]int
    for i in 0..6000 {
        x := below(&g, 6)
        seen[x] += 1
        r := range(&g, -3, 4)
        assert(r >= -3 && r < 4)
        f := float01(&g)
        assert(f >= 0.0 && f < 1.0)
    }
    for k in seen { assert(k > 800 && k < 1200) }
    one := below(&g, 1)
    assert(one == 0)
    full := range(&g, -0x7FFF_FFFF_FFFF_FFFF - 1, 0x7FFF_FFFF_FFFF_FFFF)
    assert(full < 0x7FFF_FFFF_FFFF_FFFF)
}

test "shuffle keeps the elements" {
    g := gen(3)
    xs: [50]int
    for i in 0..50 { xs[i] = i }
    shuffle(&g, xs[..])
    seen: [50]bool
    moved := 0
    for x, i in xs {
        assert(!seen[x])
        seen[x] = true
        if x != i { moved += 1 }
    }
    assert(moved > 0)
    empty: []int
    shuffle(&g, empty)
}

test "gen_random fills with the generator's bytes" {
    g := gen(9)
    r := gen_random(&g)
    b: [11]u8
    e := fill(&r, b[..])
    assert(e == ok)
    h := gen(9)
    x := next(&h)
    assert(b[0] == truncate(u8, x) && b[7] == truncate(u8, x >> 56))
    y := next(&h)
    assert(b[8] == truncate(u8, y) && b[10] == truncate(u8, y >> 16))
    u := unsupported(to_any(&g))
    _, err := bits64(&u)
    assert(err == Unsupported)
    _, err2 := gen_from(&u)
    assert(err2 == Unsupported)
}

test "the test System's random is a fixed sequence" (sys: *System) {
    // test.system: splitmix64 from 0, restarted for each test
    x, err := bits64(sys.random)
    assert(err == ok && x == 0xE220_A839_7B1D_CDAF)
}

test "the test System's random restarts for each test" (sys: *System) {
    x, err := bits64(sys.random)
    assert(err == ok && x == 0xE220_A839_7B1D_CDAF)
}
