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
