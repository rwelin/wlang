// std/time (spec §18.4). STAGE-0 STUB.
core :: import "std/core"

pub Clock :: core.Clock

pub monotonic_ns :: fn(c: *Clock) -> i64 { return c.monotonic(c.data) }
pub wall_ns      :: fn(c: *Clock) -> i64 { return c.wall(c.data) }
