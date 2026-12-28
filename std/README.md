# W standard library (stage 0)

Declarations follow spec §18.2–§18.5 exactly. The **non-generic** functions
have real implementations in W, run by the stage-0 interpreter (`w run`,
`w test`): `str` (UTF-8 validation, copies, comparison, search, decoding,
`Builder`), `fmt` (§22.9, extended to every integer and float width),
`mem` (`Arena`), `fs` (`read_all`, `write_all`, `free_list`), `io`, `diag`
(`Collector`, `writer_sink`), `c`, `proc`, `time`. Capabilities
(`System`, allocators, files, clock, process) are provided by the host
(`stage0/src/host.c`, see `docs/ir.md` §7.4); `std/raw` functions are
interpreter intrinsics.

Stage-0 extensions beyond §18 (kept minimal): `diag.collector_free`.

Generic functions (`mem.new`, `mem.free_slice`, ...) are declared with their
spec signatures but still have placeholder bodies: stage 0 does not
instantiate generics yet (stage 3b), and calls to them report "requires
compile-time execution (not yet implemented)".
