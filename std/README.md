# W standard library (stage-0 stubs)

**These modules are stubs.** They exist so that the stage-0 checker
(`stage0/`, `w check`) can resolve imports and type-check programs against
the normative signatures of spec §18. Declarations follow §18.2–§18.5
exactly; function bodies are placeholders (`panic("std stub ...")`) unless a
real body is trivial or is given by the spec itself (`std/fmt` follows
§22.9). The real library is written in stage 5.

Generic functions (`mem.new`, `mem.free_slice`, `raw.load`, ...) are declared
with their spec signatures; stage 0 does not check generic bodies, and calls
to them report "requires compile-time execution (not yet implemented)".
