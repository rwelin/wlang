# 002 — C name collision between a W declaration and a prelude check typedef

**Spec rules:** `ctarget.c89`, `conf.impl.accept`.

**Program:** module `check/` declares `pub block :: fn(x: int) -> int`; `main.w`
calls it.

**Expected:** `w build --target=c` produces C that compiles; the program exits
with status 0.

**Actual:** the generated C declares the function as `w_check_block`, which is
also the name of a typedef the prelude creates with
`W_CHECK(block, sizeof(w_block) == …)` (`#define W_CHECK(name, cond) typedef
char w_check_##name[…]`).  gcc rejects the file: "'w_check_block' redeclared
as different kind of symbol".  The same happens for a module `check` with a
declaration named `al8`, `any`, `dbl`, `flt`, `fnptr8`, `ptr8`, `ref`,
`sizet`, `slice`, `t<N>_f<M>`, `t<N>_size`.  (`w run`, the interpreter, is not
affected.)

**Reproduce:**

```
cd compiler/stage0-bugs/002-c-name-collision
../../../stage0/build/w build --target=c -o /tmp/b2.c . && gcc -std=c89 -o /tmp/b2 /tmp/b2.c -lm
```

**Workaround in w1:** the checker's block function is named `check_block`
(src/check/stmt.w).

## Status: FIXED (stage0)

**Fix:** the collision was not specific to `check`: every W function was
named `w_<module>_<name>`, in the same `w_` namespace as the prelude and
runtime (`w_buf_puts`, `w_ck_add_s64`, `w_e_add`, …), so many module/name
pairs collided. stage0's C target now names W functions `wf_<sanitized
display name>[_N]` (`src/cgen.c`, `FN_PREFIX`), a prefix that no prelude,
runtime or float-formatter identifier uses; `make test-c` (and its emul/asan
variants) first runs `make check-c-names`, which fails if one ever does. The
other generated names (`w_`/`W_` tables and temporaries, types `t<N>_…`,
locals `rN`, labels `bN`) cannot begin with `wf_`. The scheme is documented
in `docs/design.md` §13.1 ("Functions").

**Regression test:** `tests/conformance/14-memory/c_names/` (kind `c-run`):
this program extended with `check.ref`, `check.slice`, `check.t1_size`,
`buf.puts`, `buf.putc`, `ck.add_s64`, `e.add`, `e.mul` (the last two collide
with the emulated-64-bit helpers, so `make test-c-emul` covers them).

**For the compiler:** nothing needs to change; `check_block` keeps its name
(within module `check` it reads better than `block`).
