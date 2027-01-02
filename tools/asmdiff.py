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
# change (docs/design.md decision 91). With IR, the output of `w1 dump-ir
# --all` for the same program, each function's tests must be its tested
# trace ops (trace_ret_if, trace_exit_if, trace_release_ok) and its calls
# before the stubs its untested ones, which lowering places only in
# blocks that errors reach: so no call can sit on a success path unseen.
# Functions the dump does not show (instances, trace-free variants) are
# counted. The placement is checked on the IR: on the paths from the
# entry that take no error edge (the failing side of a test of an Error
# against a constant, a nonzero case of a switch on an Error), no
# trace_enter or trace_release, and no untested trace_ret or trace_exit
# except of a nonzero constant error.
#
#   python3 tools/asmdiff.py OFF ON [IR]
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
# Untested trace ops on success paths of the IR dump at path: (function,
# block, instruction) for each.
def placement(path):
    bad = []; nf = 0
    funcs = []; cur = None
    for ln in open(path):
        m = re.match(r'^func (\S+) :', ln)
        if m: cur = [m.group(1), collections.OrderedDict()]; funcs.append(cur); blk = None; continue
        m = re.match(r'^  (b\d+):', ln)
        if m and cur: blk = m.group(1); cur[1][blk] = []; continue
        if cur and blk and ln.startswith('    '): cur[1][blk].append(ln.strip())
    for name, blocks in funcs:
        nf += 1
        ty = {}; ck = {}
        for b, ins in blocks.items():
            for t in ins:
                m = re.match(r'^(%\d+) (\S+) = (.*)$', t)
                if m:
                    ty[m.group(1)] = m.group(2)
                    c = re.match(r'^const (\d+)$', m.group(3))
                    if c and m.group(2) == 'Error': ck[m.group(1)] = int(c.group(1))
        tests = {}
        for b, ins in blocks.items():
            for t in ins:
                m = re.match(r'^(%\d+) bool = (ne|eq) (%\d+), (%\d+)$', t)
                if m:
                    x, y = m.group(3), m.group(4)
                    k = ck.get(y, ck.get(x))
                    if k is not None and (ty.get(x) == 'Error' or ty.get(y) == 'Error'):
                        err_when = (m.group(2) == 'ne') == (k == 0)   # true edge is the error one
                        tests[m.group(1)] = err_when
        succ = collections.defaultdict(list)   # success edges
        for b, ins in blocks.items():
            if not ins: continue
            t = ins[-1]
            m = re.match(r'^br (%\d+), (b\d+), (b\d+)', t)
            if m:
                c = m.group(1)
                if c in tests:
                    succ[b].append(m.group(3) if tests[c] else m.group(2))
                else:
                    succ[b] += [m.group(2), m.group(3)]
                continue
            m = re.match(r'^switch (%\d+), \[(.*)\], (b\d+)', t)
            if m:
                cases = re.findall(r'(\d+): (b\d+)', m.group(2))
                if ty.get(m.group(1)) == 'Error':
                    succ[b] += [bb for k, bb in cases if k == '0']
                else:
                    succ[b] += [bb for k, bb in cases] + [m.group(3)]
                continue
            succ[b] += re.findall(r'\b(b\d+)\b', t) if t.startswith('jmp') else []
        seen = set(); st = ['b0'] if 'b0' in blocks else []
        while st:
            b = st.pop()
            if b in seen: continue
            seen.add(b); st += succ[b]
        for b in seen:
            nz = set(r for r, k in ck.items() if k != 0)
            for t in blocks[b]:
                m = re.match(r'^(%\d+) Error = mov (%\d+)$', t)
                if m and m.group(2) in nz: nz.add(m.group(1))
                op = t.split()[0]
                if op in ('trace_enter', 'trace_release'):
                    bad.append((name, b, t))
                elif op in ('trace_ret', 'trace_exit') and t.split()[1].rstrip(',') not in nz:
                    bad.append((name, b, t))
    return nf, bad

off, on = funcs(sys.argv[1]), funcs(sys.argv[2])
ir = None
if len(sys.argv) > 3:
    ir = collections.defaultdict(lambda: [0, 0]); cur = None
    for ln in open(sys.argv[3]):
        m = re.match(r'^func (\S+) :', ln)
        if m: cur = m.group(1); ir[cur]; continue
        m = re.match(r'^    (trace_\w+)', ln)
        if m and cur is not None:
            ir[cur][0 if m.group(1) in ('trace_ret_if', 'trace_exit_if', 'trace_release_ok') else 1] += 1
path_ok = re.compile(r'^(cbnz|cbz)\s+w\d+, ADDR$|^ldr\s+[wx]\d+, \[(sp|x29), IMM\]$')
call_ok = re.compile(r'^mov\s+w10, w\d+$|^mov\s+w10, wzr$|^mov\s+x9, IMM$|^movk\s+x9, IMM, lsl IMM$|^bl\s+<w_tr_\w+>$')
stub_ok = re.compile(call_ok.pattern + r'|^b\s+ADDR$')
kinds = collections.Counter(); calls = collections.Counter(); tests = 0; badf = []
checked = 0; unchecked = []
for name, a in off.items():
    b = on.get(name)
    if b is None: continue
    ta = [x[1] for x in a]; tb = [x[1] for x in b]
    ops = difflib.SequenceMatcher(None, ta, tb, autojunk=False).get_opcodes()
    targets = [b[j][2] for op, i1, i2, j1, j2 in ops if op == 'insert' for j in range(j1, j2) if b[j][2] is not None]
    j0 = len(b)
    if targets: j0 = min(j for j in range(len(b)) if b[j][0] >= min(targets))
    off_stub = collections.Counter(); on_stub = collections.Counter()
    ft = fc = 0
    for op, i1, i2, j1, j2 in ops:
        if j1 >= j0:
            off_stub.update(ta[i1:i2]); on_stub.update(tb[j1:j2]); continue
        if op == 'equal': continue
        if op != 'insert' or j2 > j0:
            badf.append((name, op, ta[i1:i2][:4], tb[j1:j2][:4])); continue
        for t in tb[j1:j2]:
            if path_ok.match(t):
                if t.startswith('cb'): tests += 1; ft += 1
                kinds[t.split()[0]] += 1
            elif call_ok.match(t):
                calls[t.split()[0]] += 1
                if t.startswith('bl'): fc += 1
            else:
                badf.append((name, 'body', [], [t]))
    for t, c in (on_stub - off_stub).items():
        if not stub_ok.match(t): badf.append((name, 'stub', [], [t]))
    for t, c in (off_stub - on_stub).items():
        badf.append((name, 'stub removed', [t], []))
    if ir is not None and (ft or fc or name in ir):
        if name not in ir:
            unchecked.append(name)
        else:
            checked += 1
            if [ft, fc] != ir[name]: badf.append((name, 'ir', ['tested/untested', ir[name]], [ft, fc]))
print('functions', len(off), 'tests added', tests)
print('added on the success path, by kind', dict(kinds))
print('added error-path calls, by kind', dict(calls))
print('non-trace changes', len(badf))
for x in badf[:40]: print(' ', x)
if ir is not None:
    print('checked against the IR', checked, 'not in the dump', len(unchecked), unchecked[:10])
    nf, misplaced = placement(sys.argv[3])
    print('IR functions', nf, 'untested trace ops on success paths', len(misplaced))
    for x in misplaced[:20]: print(' ', x)
only_on = [n for n in on if n not in off]
print('only in ON:', len(only_on), only_on[:20])
