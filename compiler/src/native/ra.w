// native/ra.w: register allocation (docs/native-aarch64.md "Registers").
//
// Phase 1: no allocation; every register lives in its stack slot.

RA :: struct {
    used: vec.Vec(bool)     // per IR register: read or written somewhere
}

ra_release :: fn(g: *Gen) { vec.free(&g.ra.used, g.a) }

ra_allocate :: fn(g: *Gen) {
    vec.clear(&g.ra.used)
    for r in 0..g.nr { vec.push(&g.ra.used, g.a, true) }
}
