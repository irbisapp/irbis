#!/usr/bin/env python3
"""See-through on against off, taking turns: memory, processor time and energy of Nokto, plus the processor time of macOS's window server, which does the blurring."""
import json, os, shutil, statistics, subprocess, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import measure as m
b = m.ROOT + '/native/build/NoktoDriver.app'; subprocess.run(['swiftc', '-O', m.HERE + '/probe.swift', '-o', m.PROBE], check=True); res = {'on': [], 'off': []}
def ws(): t = m.sh('/bin/ps', '-axo', 'time=,comm=').splitlines(); t = next(l for l in t if l.endswith('/WindowServer')).split()[0].split(':'); return sum(float(x) * 60 ** i for i, x in enumerate(reversed(t)))
clean = m.clean_env
for r in range(2):
  for mode in ('on', 'off'):
    home = tempfile.mkdtemp(prefix='nokto-glass-'); m.clean_env = lambda h, n: {**clean(h, n), **({'NOKTO_OPAQUE': '1'} if mode == 'off' else {})}
    try:
      m.prepare(home, 'nokto-native'); p, *_ = m.launch(b, home, 'nokto-native'); time.sleep(4); e0, w0 = float(m.probe('energy', p.pid)), ws(); s = m.sample(p.pid, b, 9); e1, w1 = float(m.probe('energy', p.pid)), ws(); m.quit_(p)
      res[mode].append(dict(memory_mb=round(s['memory'] / 1048576, 1), cpu_percent=s['cpu_percent'], milliwatts=round((e1 - e0) / 9 / 1e6, 2), window_server_cpu_percent=round((w1 - w0) / 9 * 100, 1)))
    finally: shutil.rmtree(home, ignore_errors=True)
print(json.dumps(res, indent=1))
