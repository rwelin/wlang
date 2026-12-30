// The first construct contains another one; a later one follows.
g :: fn(p: int) {
    parallel(p) {
        x := #quote(1)
    }
}
#tag 1
T :: 2
