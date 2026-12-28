u :: import "util"
f :: fn() -> int {
    h := u.handle()
    return u.use(h)
}
