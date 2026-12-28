u :: import "util"
f :: fn() -> int {
    b : u.Box
    c := u.Box.{}
    d := c
    e := u.make(3)
    _ = b; _ = d
    return u.get(&e)
}
