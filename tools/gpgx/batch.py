#!/usr/bin/env python3
"""batch.py <outdir> <name=rom.bin> ... [--random 1,2,3] [--fixed] [-j 4] [--region pal]
Runs run_gpgx.py for every ROM with fixed inputs (seeded RNG) and/or random inputs
(unseeded RNG), in parallel, and prints a table of the lag after the coin (lagt) at
the end of the game plus the palette-split counters.  Same measurement as phase 3."""
import os, re, subprocess, sys, itertools
from concurrent.futures import ThreadPoolExecutor
args = sys.argv[1:]; out = args.pop(0)
roms, rnd, fixed, jobs, extra = [], [], False, 4, []
while args:
    a = args.pop(0)
    if a == '--random': rnd = [int(x) for x in args.pop(0).split(',')]
    elif a == '--fixed': fixed = True
    elif a == '-j': jobs = int(args.pop(0))
    elif a == '--region': extra += ['--region', args.pop(0)]
    else: n, r = a.split('=', 1); roms.append((n, r))
runner = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'run_gpgx.py')
tasks = []
for n, r in roms:
    if fixed: tasks.append((n, 'fixed', r, ['--seed']))
    for s in rnd: tasks.append((n, 'rnd%d' % s, r, ['--random', str(s)]))
def run(t):
    n, k, r, opt = t
    d = os.path.join(out, n, k)
    os.makedirs(d, exist_ok=True)
    subprocess.run(['timeout', '-s', 'KILL', '1200', sys.executable, runner, r, d, '--snapevery', '0'] + opt + extra,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    L = open(os.path.join(d, 'log.txt')).read()
    lag = re.findall(r'lagt=(-?\d+)', L); lagc = re.findall(r'lagc=(-?\d+)', L); pr = re.findall(r'prof alloc=(\d+) .*lost=(\d+) skip=\d+ ok=(\d+)', L)
    G = re.findall(r'G=(\d+)', L); ex = re.findall(r'm5miss=(\d+) .*early=(\d+) stale=(\d+)', L)
    if pr and ex: pr[-1] += ex[-1]
    return t, int(lag[-1]) if lag else None, pr[-1] if pr else None, int(G[-1]) if G else 0
with ThreadPoolExecutor(jobs) as ex: res = list(ex.map(run, tasks))
keys = sorted(set(t[1] for t, *_ in res), key=lambda k: (k != 'fixed', k))
print('| build | ' + ' | '.join(keys) + ' |'); print('|---' * (len(keys) + 1) + '|')
for n, _ in roms:
    row = []
    for k in keys:
        m = [x for x in res if x[0][0] == n and x[0][1] == k][0]
        _, lag, pr, g = m
        row.append('%s%s' % (lag, '' if not pr or pr[2] == '0' else ' (%s lost %s early /%s%s)' % (pr[1], pr[4] if len(pr) > 3 else '?', pr[2], '' if len(pr) < 4 or pr[3] == '0' else ' MISS %s' % pr[3])) + ('' if g >= 9850 else ' [G=%d]' % g))
    print('| %s | ' % n + ' | '.join(row) + ' | mean lag %.1f |' % (sum(x[1] for x in res if x[0][0] == n) / len(keys)))
