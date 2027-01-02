#!/usr/bin/env python3
# asmdiff: what one linux-aarch64 executable of w1 adds to another, per
# function (objdump -d; addresses, branch targets and immediates
# normalised). Built from the same sources with --error-trace=off and on,
# the only additions in function bodies must be the trace's:
#
# - before the function's first trace stub (the lowest target of an
#   added cbnz/cbz): a cbnz/cbz at each forwarding return or an ldr where
#   the result is spilled, which the success path pays; and the calls of
#   the untested trace operations in blocks that only errors reach
#   (mov w10 / mov x9 / movk x9, then bl to a trace wrapper by name);
# - from the first stub on: the stubs (those instructions and a b back),
#   compared as multisets since the other stubs move.
#
# Anything else, a b before the stubs included, is listed as a non-trace
# change (docs/design.md decision 91).
#
#   python3 tools/asmdiff.py OFF ON
import subprocess, sys, re, collections, difflib
def funcs(path):
    out = subprocess.run(['objdump', '-d', '--no-show-raw-insn', path], capture_output=True, text=True).stdout
    fs = collections.OrderedDict(); cur = None
    for ln in out.split('\n'):
        m = re.match(r'^[0-9a-f]+ <(.*)>:$', ln)
        if m: cur = m.group(1); fs[cur] = []; continue
        m = re.match(r'^\s+([0-9a-f]+):\s+(.*)$', ln)
        if m and cur is not None:
            t = re.sub(r'\s*//.*$', '', m.group(2))
            tgt = None
            m2 = re.match(r'^(cbnz|cbz)\s+w\d+, ([0-9a-f]+) <', t)
            if m2: tgt = int(m2.group(2), 16)
            t = re.sub(r'^bl\s+[0-9a-f]+ <([^>+]*)[^>]*>', r'bl <\1>', t)    # calls keep their callee
            t = re.sub(r'[0-9a-f]+ <[^>]*>', 'ADDR', t)
            t = re.sub(r'#-?0x[0-9a-f]+|#-?\d+', 'IMM', t)
            fs[cur].append((int(m.group(1), 16), t.strip(), tgt))
    return fs
off, on = funcs(sys.argv[1]), funcs(sys.argv[2])
path_ok = re.compile(r'^(cbnz|cbz)\s+w\d+, ADDR$|^ldr\s+x\d+, \[')
call_ok = re.compile(r'^mov\s+w10, w\d+$|^mov\s+w10, wzr$|^mov\s+x9, IMM$|^movk\s+x9, IMM, lsl IMM$|^bl\s+<w_tr_\w+>$')
stub_ok = re.compile(call_ok.pattern + r'|^b\s+ADDR$')
kinds = collections.Counter(); calls = collections.Counter(); tests = 0; badf = []
for name, a in off.items():
    b = on.get(name)
    if b is None: continue
    ta = [x[1] for x in a]; tb = [x[1] for x in b]
    ops = difflib.SequenceMatcher(None, ta, tb, autojunk=False).get_opcodes()
    targets = [b[j][2] for op, i1, i2, j1, j2 in ops if op == 'insert' for j in range(j1, j2) if b[j][2] is not None]
    j0 = len(b)
    if targets: j0 = min(j for j in range(len(b)) if b[j][0] >= min(targets))
    off_stub = collections.Counter(); on_stub = collections.Counter()
    for op, i1, i2, j1, j2 in ops:
        if j1 >= j0:
            off_stub.update(ta[i1:i2]); on_stub.update(tb[j1:j2]); continue
        if op == 'equal': continue
        if op != 'insert' or j2 > j0:
            badf.append((name, op, ta[i1:i2][:4], tb[j1:j2][:4])); continue
        for t in tb[j1:j2]:
            if path_ok.match(t):
                if t.startswith('cb'): tests += 1
                kinds[t.split()[0]] += 1
            elif call_ok.match(t):
                calls[t.split()[0]] += 1
            else:
                badf.append((name, 'body', [], [t]))
    for t, c in (on_stub - off_stub).items():
        if not stub_ok.match(t): badf.append((name, 'stub', [], [t]))
    for t, c in (off_stub - on_stub).items():
        badf.append((name, 'stub removed', [t], []))
print('functions', len(off), 'tests added', tests)
print('added on the success path, by kind', dict(kinds))
print('added error-path calls, by kind', dict(calls))
print('non-trace changes', len(badf))
for x in badf[:40]: print(' ', x)
only_on = [n for n in on if n not in off]
print('only in ON:', len(only_on), only_on[:20])
