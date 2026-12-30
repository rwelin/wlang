// The examples of std/soa, shown in its reference (std/STYLE.md §11).
soa :: import "std/soa"

Particle :: struct { x: f64; y: f64 }
@soa.derive(Particle, Particles, particles_make, particles_free, particle_get, particle_set)

test "example: soa.derive" (sys: *System) {
    ps, err := particles_make(sys.alloc, 100)
    assert(err == ok)
    defer particles_free(sys.alloc, ps)
    particle_set(&ps, 7, Particle.{ x = 1.0, y = 2.0 })
    sum := 0.0
    for x in ps.x { sum += x }     // one field, contiguous
    assert(sum == 1.0 && particle_get(&ps, 7).y == 2.0)
}
