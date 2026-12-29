// std/rt/test.w: the test runner of `w1 build --test` (spec §19, output
// as `w test`).  A trap in a test resumes the runner through ctx_restore;
// the frame region is reset and the stack limit restored.

TestFn :: fn(sys: *System)

run_tests :: fn(st0: *State) -> int {
    st := st0
    sys := make_system(st, true)
    nt := cast(int, info_at(st, INFO_NTESTS))
    tests := cast(uint, info_at(st, INFO_TESTS))
    passed := 0
    failed := 0
    for i in 0..nt {
        e := tests + cast(uint, 16 * i)
        buf_text(&st.out, st, cast(u64, ld32(e)), cast(u64, ld32(e + 4)))
        buf_str(&st.out, " ... ")
        st.capt.n = 0
        st.tout.n = 0
        st.tseq0 = st.seq
        st.in_test = true
        good := true
        if ctx_save(ctx_addr(st)) == 0 {
            unsafe {
                f := raw.load(TestFn, cast(rawptr, e + 8))
                f(sys)
            }
        } else {
            good = false
            st = state()
            frame_reset(st)
        }
        st = state()
        st.in_test = false
        if good { good = leaks(st) }
        if good {
            passed += 1
            buf_str(&st.out, "ok\n")
        } else {
            failed += 1
            buf_str(&st.out, "FAIL\n")
        }
        buf_put(&st.out, st.tout.p, st.tout.n)
        if !good && st.capt.n > 0 {
            buf_str(&st.out, "--- output\n")
            buf_put(&st.out, st.capt.p, st.capt.n)
            if ld8(st.capt.p + cast(uint, st.capt.n - 1)) != '\n' { buf_byte(&st.out, '\n') }
            buf_str(&st.out, "---\n")
        }
        if st.out.n > 65536 { flush_out(st) }
    }
    buf_int(&st.out, passed)
    buf_str(&st.out, " passed, ")
    buf_int(&st.out, failed)
    buf_str(&st.out, " failed\n")
    if failed > 0 { return 1 }
    return 0
}

// Reports (into tout) and frees the blocks of the test allocator allocated
// during the current test; whether there were none.
leaks :: fn(st: *State) -> bool {
    nl := 0
    b := st.live_first
    while b != 0 {
        if ld64(b + 32) >= st.tseq0 { nl += 1 }
        b = cast(uint, ld64(b + 8))
    }
    if nl == 0 { return true }
    t := &st.tout
    buf_str(t, "leak: ")
    buf_int(t, nl)
    if nl == 1 { buf_str(t, " allocation was not freed\n") } else { buf_str(t, " allocations were not freed\n") }
    b = st.live_first
    while b != 0 {
        next := cast(uint, ld64(b + 8))
        if ld64(b + 32) >= st.tseq0 {
            buf_str(t, "  ")
            buf_uint(t, ld64(b + 40))
            buf_str(t, " bytes allocated at ")
            k := ld32(b + 48)
            if k != 0 && site_field(st, k, 3) > 0 {
                buf_text(t, st, site_field(st, k, 2), site_field(st, k, 3))
                buf_str(t, " in ")
                buf_text(t, st, site_field(st, k, 4), site_field(st, k, 5))
            } else {
                buf_str(t, "?")
            }
            buf_byte(t, '\n')
            heap_free(st, b)
        }
        b = next
    }
    return false
}
