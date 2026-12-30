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
        report.test_start(&st.outw, text(st, cast(u64, ld32(e)), cast(u64, ld32(e + 4))))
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
        if good { passed += 1 } else { failed += 1 }
        report.test_result(&st.outw, good)
        buf_put(&st.out, st.tout.p, st.tout.n)
        if !good { report.test_output(&st.outw, buf_view(&st.capt)) }
        if st.out.n > 65536 { flush_out(st) }
    }
    report.test_totals(&st.outw, passed, failed)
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
    report.leaks(&st.toutw, nl)
    b = st.live_first
    while b != 0 {
        next := cast(uint, ld64(b + 8))
        if ld64(b + 32) >= st.tseq0 {
            k := ld32(b + 48)
            report.leak(&st.toutw, ld64(b + 40), site_text(st, k, 2), site_text(st, k, 4))
            heap_free(st, b)
        }
        b = next
    }
    return false
}
