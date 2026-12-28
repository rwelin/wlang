// std/proc (spec §18.4). STAGE-0 STUB.
core :: import "std/core"

pub Process :: core.Process

pub env :: fn(p: *Process, name: string) -> ?string { return p.env(p.data, name) }
