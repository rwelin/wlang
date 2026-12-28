util :: import "util"
f :: fn() -> int {
    b : util.Box(int)
    b.v = 1
    return b.count
}
