> **Design note for a user decision (CL18, TD-C12), 2027-01-02.** Nothing
> here is implemented. Once the user picks an option, this note becomes
> the plan for the work, and it is deleted when that work is done (the
> result goes into the spec's `ctarget.c89`, compiler/README "The C target"
> and docs/tech-debt.md). Line numbers are for main at 5a72d18.

# The C target's system headers: one unit or two

## Options

| | output of `w build --target=c -o prog.c` | `#foreign` vs the headers | `HEADER_FUNCS` (228 names) | per test program (hello, gcc) | spec, users | bootstrap |
|---|---|---|---|---|---|---|
| **A. Two files** (recommended) | `prog.c` (program, 4 small headers) + `prog_rt.c` (the fixed shim, 17 headers) | conflicts only with `<string.h>` (a fixed C89 header) | down to string.h's 22 names, complete | −85 ms at -O0 (of 1.0 s), −225 ms at -O2 (of 3.1 s), about 7 %, when the shim object is reused | `ctarget.c89` changes from one file to two; `cc prog.c prog_rt.c` | `bootstrap/w1.c` + `bootstrap/w1_rt.c` |
| **B. One file + installed shim** | `prog.c`; the shim is compiled from `$W_STD/rt/c` | as A | as A | as A | as A, and the C is not self-contained: it needs the same std version | `w1.c` + the copy of std in the tree |
| **C. One file, shim after the program with only its headers** | `prog.c` | **does not work**: a conflicting declaration is an error in any order and at any scope (checked, below) | stays | none | none | none |
| **D. Keep one file** (status quo) | `prog.c` | conflicts with all 17 headers; the list covers 228 of the about 590 functions they declare, so `#foreign "pipe"` fails today (checked, below) | stays; completing it means generating it from the headers of the host's C library | none | none | none |

## The claim: a `#foreign` conflicts with every header of its unit

True, whatever the include order and the scope of the declaration. With
gcc 14 (clang agrees):

- `extern unsigned long strlen(void *);` at file scope, then `#include
  <string.h>` after the program: `error: conflicting types for 'strlen'`.
  The header comes later, but C requires every declaration of one
  function in a translation unit to be compatible.
- The same `extern` inside a function body (block scope): the same error
  at the header's declaration, since the two declarations still refer to
  the same external function.
- Without any header, gcc still warns (`-Wbuiltin-declaration-mismatch`,
  on by default) and clang too (`-Wincompatible-library-redeclaration`),
  because both know the C library functions as builtins. The prelude
  already has the gcc pragma; option A or B needs the clang one as well
  (each in its compiler's branch: each compiler rejects the other's name
  under `-Werror`).

So option C is impossible, and in one unit only the list can avoid the
conflict. The list is also incomplete: of the about 590 function names the
17 headers declare on this host (glibc), `HEADER_FUNCS` has 228. A
`#foreign` of another one with a W view that differs from the header
fails to compile. Checked: `c_pipe :: #foreign "pipe" unsafe fn(p:
rawptr) -> c.int` gives `error: conflicting types for 'pipe'; have
'int(void *)'` (unistd.h declares `int pipe(int [2])`). Other names not
in the list include `getpid`, `dup2`, `kill`, `sleep`, `strdup`,
`signal`, `raise`, `isatty`, `getcwd`, `chdir`, `access` and `readlink`.
On another C library (musl, macOS) the set differs again.

## What the program unit needs

Of the C library the generated code itself (`cgen`, not the shim) calls
only `memcpy`, `memset`, `memcmp`, `memmove` and `fabs`, and uses
`size_t`, `ptrdiff_t`, `offsetof`, the `limits.h` and `float.h` limits.
So its headers are `<stddef.h>`, `<limits.h>`, `<float.h>` and
`<string.h>`, with `fabs` as `__builtin_fabs` (GNU C) or a shim helper.
Preprocessed, they are 53 lines instead of 1 576 for the 17.
`<string.h>` stays because the library functions cannot be declared
portably without it (`size_t` comes from a header, C89 §7.1.7). Its 22
function names are fixed by C89, so the list of names left is complete by
construction. The C-keyword list of `ctype.w` (`C_RESERVED`) loses the
POSIX macros `major`, `minor`, `makedev` and `st_atime`/`st_mtime`/`st_ctime`.

## The interface between the two units (A and B)

Today the shim (`std/rt/c/body.c`) uses four static names of the program:
`w_sdu` (the static data, through `W_SD`), `w_init_consts`, `w_test_call`
and `wr_start`. They get external linkage. The program uses the shim's
globals (`w_tp`, `w_cs`, `w_us`, `w_stack_lim`), its `w_os_*` functions
(already `#foreign`), and the helpers of the generated code (`w_fmin`,
`w_fmax`, `w_f64_to_f32`, `w_f64_of`, `w_f32_of`, `w_rel_*`, the 64-bit
emulation `w_e_*`, `w_ck64*`, `w_ck_n`). In one unit gcc -O2 can inline
those helpers; in two it cannot. The float helpers are rare, and the
emulation only matters for `c-emul`, which tests correctness, but `make
bench` (under the lock) has to confirm that nothing slows down. If
something does, those helpers move into the program's prelude as static
functions (they need no system header), referenced as the runtime's entry
points are since TD-C21 so that no compiler reports them unused.
Both units take the prelude (`head.h`: types, macros, the assumption
checks) inline, so each file compiles alone, and both must be compiled
with the same `-D` options (`W_EMULATE_I64` changes `w_i64`).

## What each option changes

| | A. two files | B. installed shim | D. status quo |
|---|---|---|---|
| **users** | `w1 build --target=c -o prog.c` writes `prog.c` and `prog_rt.c`; `cc -std=c89 -o prog prog.c prog_rt.c -lm`. The two stay a self-contained pair that can be shipped. `w1 build` without `--target` compiles both and removes both. | `cc prog.c $W_STD/rt/c/rt.c`: the generated C is tied to the std it came from (a version mismatch links but may misbehave) | nothing |
| **spec, docs** | `ctarget.c89`: "two C source files, the program and the runtime shim, compiled together"; `ctarget.foreign`: no change; design.md §13.1 (the bootstrap picture, "the C file stays the portable seed"), compiler/README "The C target", the top README's build line | as A, and where the shim comes from | nothing |
| **ctarget tests** (`14-memory/c_*.w`, kind `c-run`) | run.sh compiles both files; `c_foreign`/`c_libc` keep passing, and a new test for a POSIX `#foreign` (`pipe`) passes | as A | a `pipe` test would fail |
| **`tests/conformance/run.sh`** | `cbuild` compiles `prog.c prog_rt.c` (about 3 lines); `-fsyntax-only` (`W_CSYNTAX`) takes `prog.c` alone | as A, with the std path | nothing |
| **`compiler/tests/backend_tests.sh`, `tools/std_test.sh`** | compile the shim once per configuration (`cc $FLAGS -c -o $WORK/rt.o`, warnings as errors), then link `rt.o` into each program. That reuse is where the time goes down | as A | nothing |
| **`tools/cc_cached.sh`** | accepts several inputs (`.c` and `.o`) and hashes the contents of each; today it takes exactly one `.c` | as A | nothing |
| **c-emul** (`-DW_EMULATE_I64 -DW_NO_POSIX`, `-fsyntax-only` for the unselected programs) | one `rt.o` with those flags; the unselected programs only need `prog.c` | as A | nothing |
| **c-asan** | one `rt.o` built with the sanitizers, so the shim is checked once, not in every program | as A | nothing |
| **`bootstrap/w1.c`** | becomes `bootstrap/w1.c` + `bootstrap/w1_rt.c` (a copy of the shim, about 1 100 lines, identical to any program's `_rt.c`). `make bootstrap`: `cc ... -o build/bin/w1 bootstrap/w1.c bootstrap/w1_rt.c -lm`; `bootstrap/update.sh` and `gen.sh` write and compare both (the fixpoint compares `w1.c`; `w1_rt.c` is fixed text); `bootstrap-fresh`, `boot-c89only`, `boot-asan` and the README's hand-build line take both. The first bootstrap-update after the change runs from a w1 built from the new sources (`BOOT_W1=`), since the old w1 writes one file. | the seed needs the std in the tree: `cc bootstrap/w1.c std/rt/c/rt.c`, and a std change to the shim can break the seed | nothing |
| **`compiler/tests/self_native.sh`** (compares C written by w1 and by natively built w1) | compares both files | as A | nothing |

## Lines and time

Measured on the Pi 5 (load about 2.3, gcc 14, three runs each):

- hello (`14-memory/c_hello.w`, 16 295 lines of C, 815 of them the shim):
  1.0 s at -O0, 3.1 s at -O2.
- The shim with the prelude and its 17 headers, compiled alone: 85 ms at
  -O0, 225 ms at -O2. This is what each program saves when the shim
  object is reused (about 7 % for a program of hello's size, and much
  less for large ones: w1 itself is 312 k lines).
- The 17 headers alone: 28 ms per compile (`-fsyntax-only`), against
  11 ms for the four the program unit would keep: about 17 ms of the
  85 ms.
- About 500 conformance programs and 40 std modules are compiled in each
  C configuration of check-all: at -O2 roughly 2 minutes of CPU per
  configuration, a few percent of check-all's 2 hours, and only when the
  C changed (the compiler cache hits otherwise).

Lines: the entry's "about −250" is too high. What goes from
`compiler/src`: `HEADER_FUNCS` and `header_declared` (45 lines, cut to a
22-name list: about −35), the volatile-pointer call path stays for
those 22 names, and `C_RESERVED` loses 6 names. What comes: two output
files in the driver and cgen (about +20), `cc_cached.sh` with several
inputs (+10), the shim object in `backend_tests.sh`/`std_test.sh`/`run.sh`
(+15), and the bootstrap pair in the Makefile, `update.sh`, `gen.sh` and
`check_fresh.sh` (+15). About line-neutral. What A buys is correctness
(every POSIX or other library function can be `#foreign`, on any C
library) and the faster test builds. It does not shorten the code.

## Recommendation

**A, two files**, if the user accepts that `--target=c` writes a pair. It
is the only option that fixes the `#foreign` conflicts for all libraries
(D can only chase them one C library at a time), it keeps the output
self-contained (B does not), and C is impossible. Size: M rather than
S–M, because the change runs through the driver, six scripts and the
bootstrap. Risk low–medium: one visible change (a second file), one
spec sentence, and a `make bench` to confirm that the out-of-line helpers
cost nothing.

If one file matters more than those gains (the spec's `ctarget.c89`
promises one file, and design.md §13.1 calls the C file "the portable
seed"), keep **D** and fix only the visible bug: add
the POSIX functions of the included headers that the list lacks (those
declared by unistd.h, fcntl.h, sys/wait.h, sys/stat.h and dirent.h),
and accept that another C library can still conflict.

Decisions for the user:

1. Two files (A) or one file (D)?
2. With A: the shim's name, `prog_rt.c` next to `prog.c` (proposed), or a
   fixed `w_rt.c` that programs in one directory share.
3. With A: should the helpers the generated code calls stay in the shim
   (simplest) unless `make bench` shows a slowdown?
