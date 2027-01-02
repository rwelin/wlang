#!/usr/bin/env python3
# asmdiff: what one linux-aarch64 executable of w1 adds to another, per
# function (objdump -d; addresses, branch targets and immediates
# normalised). Built from the same sources with --error-trace=off and on,
# the only additions in function bodies must be the trace's: cbnz/cbz at
# forwarding returns (an ldr where the result is spilled) and the stub and
# wrapper calls (mov w10 / mov x9 / movk x9 / bl / b); anything else is
# listed as a non-trace change (docs/design.md decision 91).
#
#   python3 tools/asmdiff.py OFF ON
import subprocess, sys, re, collections
def funcs(path):
    out = subprocess.run(['objdump', '-d', '--no-show-raw-insn', path], capture_output=True, text=True).stdout
    fs = collections.OrderedDict(); cur = None
    for ln in out.split('\n'):
        m = re.match(r'^[0-9a-f]+ <(.*)>:$', ln)
        if m: cur = m.group(1); fs[cur] = []; continue
        m = re.match(r'^\s+[0-9a-f]+:\s+(.*)$', ln)
        if m and cur is not None:
            t = m.group(1)
            t = re.sub(r'\s*//.*$', '', t)
            t = re.sub(r'[0-9a-f]+ <[^>]*>', 'ADDR', t)
            t = re.sub(r'#-?0x[0-9a-f]+|#-?\d+', 'IMM', t)
            fs[cur].append(t.strip())
    return fs
off, on = funcs(sys.argv[1]), funcs(sys.argv[2])
import difflib
allowed = re.compile(r'^(cbnz|cbz)\s+w\d+, ADDR$|^mov\s+w10, w\d+$|^mov\s+x9, IMM$|^movk\s+x9, IMM, lsl IMM$|^bl\s+ADDR$|^b\s+ADDR$|^mov\s+w10, wzr$|^ldr\s+x\d+, \[')
kinds = collections.Counter(); tests = 0; bad = collections.Counter(); badf = []
for name, a in off.items():
    b = on.get(name)
    if b is None: continue
    sm = difflib.SequenceMatcher(None, a, b, autojunk=False)
    for op, i1, i2, j1, j2 in sm.get_opcodes():
        if op == 'equal': continue
        if op != 'insert':
            badf.append((name, op, a[i1:i2][:4], b[j1:j2][:4])); continue
        for t in b[j1:j2]:
            if t.startswith('cbnz') or t.startswith('cbz'): tests += 1
            kinds[t.split()[0]] += 1
            if not allowed.match(t): bad[t] += 1; badf.append((name, 'insert', [], [t]))
print('functions', len(off), 'tests added', tests)
print('added by kind', dict(kinds))
print('non-trace changes', len(badf))
for x in badf[:40]: print(' ', x)
only_on = [n for n in on if n not in off]
print('only in ON:', len(only_on), only_on[:20])
