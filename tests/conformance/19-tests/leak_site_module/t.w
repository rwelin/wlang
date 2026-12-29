// the leak site is the innermost call outside std: inside the project
// module store, not the test's call of store.keep (spec 19)
store :: import "store"

test "leaks in a module" (sys: *System) {
    n := store.keep(sys.alloc, 5)
    assert(n == 5)
}
