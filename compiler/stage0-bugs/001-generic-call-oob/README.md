# 001 — out-of-bounds read when checking a generic call from a large file

**Spec rules:** `expr.call.args`, `fn.variadic.spread_rules` (E0481), `conf.impl.accept`.

**Program:** `main.w` calls the generic `v.push(&t.h, t.alloc, x)` (module `v/`,
a small file). `main.w` has many AST nodes before the call (300 constant
declarations of filler); `v/v.w` has very few.

**Expected:** `w check .` accepts the program (exit 0, no output). It is valid.

**Actual:** `stage0/build/w-asan check .` reports a heap-buffer-overflow READ
of size 1 in `check_generic_call` (`src/check_generic.c:695`); the region
overflowed is an AST node array allocated by `ast_init` for a parsed file —
apparently the callee's (small) file indexed with a node index of the
caller's (large) file. With the normal build the read hits whatever memory
follows the array; in the compiler sources this produced a spurious

```
intern/intern.w:119:25: error[E0481]: a spread argument needs a variadic function
        vec.push(&t.hashes, t.alloc, h)
                            ^
```

on a call without any spread argument (the outcome depends on heap contents
and changes as unrelated code is edited).

**Reproduce:**

```
cd compiler/stage0-bugs/001-generic-call-oob
../../../stage0/build/w-asan check .     # heap-buffer-overflow
```

**Workaround used by the compiler:** the generic helpers the compiler calls
from its large files live in `compiler/src/vec/vec.w`, which ends with a large
padding constant (`PAD_STAGE0_BUG_001`) so that its node array is larger than
any caller's; the read then stays inside the array. `make -C compiler
check-asan` runs `stage0/build/w-asan check` over the compiler to confirm no
out-of-bounds read happens. Large compiler files do not call std generics
(`mem.make`, `mem.grow`, `list`, `map`) directly; they go through `vec`.
Remove the padding once stage0 is fixed.

## Status: FIXED (stage0)

**Cause:** in `check_generic_call` (`stage0/src/check_generic.c`), the loop over
the generic's parameters runs with the generic's file entered (`G_ENTER`
switches the node table `ck.nodes` to the callee's file, so the parameter
nodes can be read). For an ordinary (non-`$`) parameter the check "is this
argument a spread?" was `ND(a).kind == N_SPREAD` on the *caller's* argument
node `a`, made while still in the callee's node table: a caller node index
read out of the callee's (smaller) array.

**Fix:** whether the last argument is a spread is computed once, in the
caller's context, before `G_ENTER`; the check uses that flag. (Only the last
argument can be a spread; an earlier one is already rejected with E0481.)

**Regression test:** `stage0/tests/programs/generic_call_files/` (this
program; run by `make test` and, where the overflow is detected, by
`make test-asan`). The compiler sources also pass `w-asan check` and
`w-asan test --all` with `PAD_STAGE0_BUG_001` removed.

**For the compiler:** the padding constant `PAD_STAGE0_BUG_001` in
`compiler/src/vec/vec.w` is no longer needed and can be removed (and the
restriction that large files call std generics only through `vec` dropped);
`make -C compiler check-asan` keeps guarding against a regression.
