pool :: import "std/pool"
fmt  :: import "std/fmt"

Monster :: struct { hp: int; target: ?pool.Handle(Monster) }

main :: fn(sys: *System) -> int {
    monsters: pool.Pool(Monster) = pool.init(sys.alloc)
    defer pool.release(&monsters)

    orc, err := pool.add(&monsters, Monster.{ hp = 30 })
    if err != ok { return 1 }
    elf, err2 := pool.add(&monsters, Monster.{ hp = 20, target = orc })
    if err2 != ok { return 1 }

    pool.get(&monsters, orc).hp -= 25
    pool.remove(&monsters, orc)                  // the orc is gone

    if t := pool.get(&monsters, elf).target {
        if m := pool.try_get(&monsters, t) {
            _ = fmt.print(sys.stdout, "target has % hp\n", m.hp)
        } else {
            _ = fmt.print(sys.stdout, "target no longer exists\n")
        }
    }
    _ = pool.get(&monsters, orc)                 // precondition: valid(p, h)
    return 0
}
