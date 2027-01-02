#!/bin/sh
# Which programs the C configurations c-emul and c-asan compile and run:
# the W_CSELECT of tests/conformance/run.sh and tools/std_test.sh
# (compiler/tests/backend_tests.sh passes it; the configuration c, the
# interpreter and the native target run every program).
#
#   compiler/tests/c_select.sh CONFIG FILE.c TEST [RULE...]
#
# FILE.c is the C that `w1 build --target=c` wrote for TEST, RULE its rule
# ids (a std module std/M has the one rule std.M, e.g. std.encoding.hex).
# Exit status 0: compile and run it in CONFIG; 1: not (c-emul still
# compiles its C with -fsyntax-only: no raw C operator on an emulated
# 64-bit integer).
#
# A configuration runs the programs that exercise what it checks, by
# their rule ids (the _R patterns) or by the macros of the generated C
# that the program's own functions use (the _M patterns; not std's or the
# runtime's functions, which every program has; the module under test of
# a std test program is the root module, so its functions count):
#
#   c-emul   -DW_EMULATE_I64 -DW_NO_POSIX: 64-bit arithmetic beyond what
#            every program does (ARITH), the C89 fallbacks of the
#            system interface (POSIX), or the error trace's calls, whose
#            operand is a 64-bit constant (TRACE)
#   c-asan   ASan + UBSan: memory (MEM), or arithmetic UBSan checks (ARITH)
#
# The macros W_CK_ADD_S, W_LT_S, W_KU and W_DIV_U are in nearly every
# program (fmt), so they select nothing.
set -u
CONFIG=$1; C=$2; TEST=$3; shift 3
ARITH_R='type.int*|type.float*|type.rune*|expr.conv*|expr.op*|lex.int*|lex.float*|std.bits*|std.math*|builtin.minmax*|trap.format.float*'
POSIX_R='core.fs*|core.proc*|core.clock*|core.system*|core.random*|std.fs*|std.proc*|std.time*|entry.sys*'
TRACE_R='err.trace*'
MEM_R='mem.*|type.slice*|type.string*|type.bytes*|type.array*|type.ptr*|type.rawptr*|type.any*|type.opt*|type.union*|type.layout*|expr.slice*|expr.index*|expr.addr*|expr.place*|std.raw*|std.pool*|std.list*|std.map*|std.str*|std.io*|std.fs*|core.alloc*|core.fs*|core.proc*|core.writer*|ffi.*|ctarget.*|generic.any*|err.detail*|stmt.defer*|limit.*|trap.kinds*|fn.variadic*'
ARITH_M='W_(DIV_S|REM_[SU]|MULW_[SU]|NEGW_S|AND|OR|XOR|NOT|SH[LR]_[SU]|F2[SU]|TOF(32|64)_[SU]|TOC_[SU]|OFC_[SU]|CK_(ADD|SUB|MUL)_N|ISNEG|MIN_S|MAX_S|L[ET]_U|P2U|PDS?)'
MEM_M='W_(IDX|P2U|U2P|PDS?|SPDECL|DEEP)'
case $CONFIG in
c-emul) RULES="$ARITH_R|$POSIX_R|$TRACE_R"; MACROS=$ARITH_M ;;
c-asan)
    # ASan's own stack bookkeeping warns on the deep C stack the probe
    # allows (ctarget.stack: C stack exhaustion need not be detected);
    # isolated_deep's first test overflows the stack too
    case $TEST in 17-traps/stack_overflow.w|19-tests/isolated_deep.w) exit 1 ;; esac
    RULES="$MEM_R|$ARITH_R"; MACROS="$ARITH_M|$MEM_M" ;;
*) exit 0 ;;
esac
for r in "$@"; do
    eval "case \$r in $RULES) exit 0 ;; esac"
done
[ -f "$C" ] || exit 0
awk '
    /^\/\* ---- functions ---- \*\/$/ { f = 1; next }
    /^\/\* ---- glue ---- \*\/$/ { exit }
    f && /^static .*\) \{$/ { on = !/^static .*[ *](wf_std_|wr_)[A-Za-z0-9_]*\(/ }
    f && on' "$C" | grep -Eq "\\b($MACROS)\\b"
