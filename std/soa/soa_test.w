Particle :: struct { x: f64; y: f64; alive: bool }
@derive(Particle, Particles, particles_make, particles_free, particle_get, particle_set)

test "make, set, get, free" (sys: *System) {
    ps, err := particles_make(sys.alloc, 3)
    assert(err == ok)
    defer particles_free(sys.alloc, ps)
    assert(ps.len == 3 && len(ps.x) == 3 && len(ps.alive) == 3)
    particle_set(&ps, 1, Particle.{ x = 1.5, y = -2.0, alive = true })
    p := particle_get(&ps, 1)
    assert(p.x == 1.5 && p.y == -2.0 && p.alive)
    assert(ps.y[1] == -2.0)
    q := particle_get(&ps, 0)
    assert(q.x == 0.0 && !q.alive)
}

// a struct without fields has only `len`
Unit :: struct {}
@derive(Unit, Units, units_make, units_free, unit_get, unit_set)

test "a struct without fields" (sys: *System) {
    us, err := units_make(sys.alloc, 2)
    assert(err == ok && us.len == 2)
    unit_set(&us, 1, Unit.{})
    _ = unit_get(&us, 0)
    units_free(sys.alloc, us)
}
