// std/rt/frame.w: the frame region (spec §14.6, design.md §3.3): boxes of
// address-taken locals, one header per active frame (limit.rt.frames:
// 64 MiB of boxes, 65536 frames).
//
// Layout of the mapping: a pool of FR_POOL 16-byte headers, then the boxes.
// fr_slot[d] is the header of the frame at depth d (1-based); a header
// whose generation reaches the retired value is replaced from the spare
// pool.  fr_saved[d] is the box pointer to restore at exit.

FR_DEPTH :: 65536
FR_POOL  :: 65536 + 1024
FR_BOXES :: 64 * 1024 * 1024

frame_init :: fn(st: *State) {
    m := map(FR_POOL * 16 + FR_BOXES)
    sl := map(8 * (FR_DEPTH + 1))
    sv := map(8 * (FR_DEPTH + 1))
    if m == 0 || sl == 0 || sv == 0 { oom() }
    st.fr_mem = m
    st.fr_slot = sl
    st.fr_saved = sv
    for i in 0..FR_DEPTH + 1 { st64(sl + cast(uint, 8 * i), cast(u64, m + cast(uint, 16 * i))) }
    st.fr_spare = FR_DEPTH + 1
    st.fr_box0 = m + cast(uint, FR_POOL * 16)
    st.fr_end = st.fr_box0 + cast(uint, FR_BOXES)
    st.fr_bsp = st.fr_box0
    st.fr_d = 0
}

// Enters a frame with n bytes of boxes: their base, and the generation and
// header offset of references to them.
frame_enter :: fn(n: uint) -> (rawptr, u32, u32) {
    st := state()
    base := (st.fr_bsp + 15) / 16 * 16
    if n > st.fr_end - base || st.fr_d >= FR_DEPTH {
        trap_frame(st, entry_site(st, fp()))
    }
    st.fr_d += 1
    d := cast(uint, st.fr_d)
    h := cast(uint, ld64(st.fr_slot + 8 * d))
    if ld32(h + 4) == 0 { hset(h, 1, raw.FLAG_FRAME, cast(u64, st.fr_end - h - 16)) }
    st64(st.fr_saved + 8 * d, cast(u64, st.fr_bsp))
    st.fr_bsp = base + n
    unsafe { return cast(rawptr, base), ld32(h), cast(u32, base - h) }
}

frame_exit :: fn() {
    st := state()
    d := cast(uint, st.fr_d)
    h := cast(uint, ld64(st.fr_slot + 8 * d))
    g := ld32(h) + 1
    st32(h, g)
    if g == raw.GEN_RETIRED {
        if st.fr_spare >= FR_POOL { trap_frame(st, 0) }
        st64(st.fr_slot + 8 * d, cast(u64, st.fr_mem + cast(uint, 16 * st.fr_spare)))
        st.fr_spare += 1
    }
    st.fr_bsp = cast(uint, ld64(st.fr_saved + 8 * d))
    st.fr_d -= 1
}

frame_reset :: fn(st: *State) {
    while st.fr_d > 0 { frame_exit() }
    st.fr_bsp = st.fr_box0
}
