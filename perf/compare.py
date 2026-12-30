#!/usr/bin/env python3
"""Irbis and another terminal in turns, so both meet the same Mac: burst.py N times each, then N fresh starts each.

  perf/compare.py IRBIS_DRIVER_COPY IRBIS_COPY ghostty 10 OUT.jsonl
"""
import json, os, statistics, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import burst, measure as m, shutil, tempfile
driver, app, other, n, out = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), sys.argv[5]; rows = {'irbis-native': [], other: []}
def keep(kind, name, r): open(out, 'a').write(json.dumps({'kind': kind, 'name': name, **r}) + '\n'); rows[name].append(r)
m.APPS['irbis-native'] = [driver]
for _ in range(n):
  for name in rows: keep('burst', name, burst.one(name))
m.APPS['irbis-native'] = [app]
for _ in range(n + 1): # the first start of each only warms the disk
  for name in rows:
    home = os.path.realpath(tempfile.mkdtemp(prefix='irbis-start-')); m.prepare(home, name); p, w, ready, size = m.launch(m.APPS[name][0], home, name)
    try:
      if _: keep('start', name, dict(window_s=w, prompt_s=ready, window=size))
    finally: m.quit_(p); shutil.rmtree(home, ignore_errors=True)
for name, l in rows.items():
  keys = {k for r in l for k, v in r.items() if isinstance(v, (int, float))}
  print(name, json.dumps({k: (lambda v: [round(statistics.median(v), 3), round(min(v), 3), round(max(v), 3), len(v)])([r[k] for r in l if isinstance(r.get(k), (int, float))]) for k in sorted(keys)}), {r.get('window') for r in l}, {r.get('grid') for r in l}, [r for r in l if 'skipped' in r])
