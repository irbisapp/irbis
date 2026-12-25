#!/usr/bin/env python3
"""Measures terminal apps the same way: same Mac, same blank shell setup, same steps.

  perf/measure.py                       every app it can find, idle with one tab
  perf/measure.py --app cue-electron    one app
  perf/measure.py --app nokto-native --path COPY   a copy, when your own Nokto is open
  perf/measure.py --attach PID NAME     an app that is already running, no launching or quitting

Memory is the physical footprint, the number Activity Monitor shows. Shells are counted on their own.
Only processes this script started are ever stopped.
"""
import argparse, json, os, plistlib, shutil, signal, statistics, subprocess, sys, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE); PROBE = os.path.join(tempfile.gettempdir(), f'nokto-probe-{os.getuid()}')
# The same app with the test driver built in. Scripted measurements need it; this file measures the app you use.
DRIVER = ROOT + '/native/build/NoktoDriver.app'
APPS = {
  'nokto-native': [ROOT + '/build/Nokto.app', ROOT + '/native/build/Nokto.app'], 'cue-electron': [ROOT + '/release/mac-arm64/Cue.app'],
  'ghostty': ['/Applications/Ghostty.app'], 'cmux': ['/Applications/cmux.app'], 'warp': ['/Applications/Warp.app'], 'rex': ['/Applications/Rex.app'],
}
# Reports the moment the first prompt is ready, the same way in every terminal.
ZSHRC = "PROMPT='%% '\nzmodload zsh/datetime\n[[ -f ~/ready ]] || precmd() { [[ -f ~/ready ]] || print -r -- $EPOCHREALTIME > ~/ready }\n"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout
def probe(*a): return sh(PROBE, *map(str, a))
def tree(pid):
  rows = [l.split(None, 2) for l in sh('/bin/ps', '-axo', 'pid=,ppid=,comm=').splitlines()]; kids = {}
  for p, pp, c in rows: kids.setdefault(int(pp), []).append((int(p), c))
  out, todo = [(pid, next((c for p, _, c in rows if int(p) == pid), '?'))], [pid]
  while todo:
    for k in kids.get(todo.pop(), []): out.append(k); todo.append(k[0])
  return out
SHELL = ('zsh', 'bash', 'fish', 'login', 'sh')
def split(pid, bundle):
  """The app's own processes, and everything started inside its terminals."""
  app, other = [], []
  for p, c in tree(pid): (app if c.startswith(bundle) or p == pid else other).append(p)
  return app, other
def mem(pids): return sum(int(l.split()[1]) for l in probe('mem', *pids).splitlines()) if pids else 0
def cpu(pids): r = [l.split() for l in probe('cpu', *pids).splitlines()]; return sum(float(x[1]) for x in r), sum(int(x[2]) for x in r)
def size(p): return int(sh('/usr/bin/du', '-sk', p).split()[0]) * 1024
def running(bundle): return [int(l.split(None, 1)[0]) for l in sh('/bin/ps', '-axo', 'pid=,comm=').splitlines() if l.split(None, 1)[1].startswith(bundle + '/Contents/MacOS/')]
def exe(b): return f"{b}/Contents/MacOS/{plistlib.load(open(b + '/Contents/Info.plist', 'rb'))['CFBundleExecutable']}"
def clean_env(home, name):
  e = {k: os.environ[k] for k in ('USER', 'LOGNAME', 'TMPDIR', 'LANG') if k in os.environ}
  e.update(HOME=home, SHELL='/bin/zsh', PATH='/usr/bin:/bin:/usr/sbin:/sbin'); 
  if name == 'nokto-native': e['NOKTO_PROJECT'] = home + '/project'
  if name == 'cue-electron': e['CUE_DATA_DIR'] = home + '/cue-data'
  return e
def args(name, home):
  # Ghostty starts shells through login, which would switch to the real home folder. Size and place match Nokto's window.
  if name == 'ghostty': return ['--window-width=173', '--window-height=49', '--window-position-x=40', '--window-position-y=60', '--window-save-state=never', '--font-family=Geist Mono', '--auto-update=off', '--quit-after-last-window-closed=true', f'--command=/usr/bin/env HOME={home} /bin/zsh -l']
  return ['-ApplePersistenceIgnoreState', 'YES']
def launch(b, home, name):
  if os.path.exists(home + '/ready'): os.remove(home + '/ready')
  t0 = time.time(); p = subprocess.Popen([exe(b)] + args(name, home), env=clean_env(home, name), cwd=home, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
  w = probe('window', p.pid, 15).split(); end = time.time() + 15
  while not (os.path.exists(home + '/ready') and os.path.getsize(home + '/ready')) and time.time() < end: time.sleep(.005)
  ready = float(open(home + '/ready').read()) - t0 if os.path.exists(home + '/ready') else None
  return p, (float(w[0]) - t0 if w else None), ready, (f'{w[1]}x{w[2]}' if w else None)
def crashed(p, res):
  """A run that crashed must say so, not just print fewer numbers."""
  if (p.poll() or 0) < 0: res["crashed"] = f"signal {-p.returncode}"
def quit_(p):
  p.send_signal(signal.SIGTERM)
  try: p.wait(8)
  except subprocess.TimeoutExpired: os.killpg(p.pid, signal.SIGKILL); p.wait()
def sample(pid, bundle, secs):
  app, other = split(pid, bundle); a, wa = cpu(app); t = time.time(); time.sleep(secs); b, wb = cpu(app); d = time.time() - t
  app, other = split(pid, bundle); return dict(memory=mem(app), inside=mem(other), processes=len(app), cpu_percent=round((b - a) / d * 100, 2), wakeups_per_s=round((wb - wa) / d, 1))
def prepare(home, name):
  open(home + '/.zshrc', 'w').write(ZSHRC); os.makedirs(home + '/project', exist_ok=True)
  if name == 'nokto-native': # a small repository, so the sidebar has something to show
    for i in range(12): open(f'{home}/project/file{i}.js', 'w').write(f'module.exports = {i}\n')
    for a in (['init', '-q'], ['add', '.'], ['-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'x']): subprocess.run(['git', '-C', home + '/project', *a], check=True, stdout=subprocess.DEVNULL)
  if name == 'cue-electron': # the prototype opens a terminal once it has a project
    subprocess.run(['node', HERE + '/seed-electron.cjs', home], check=True, env={**os.environ, 'HOME': home}, stdout=subprocess.DEVNULL)
def measure(name, b, runs, settle, secs):
  home = tempfile.mkdtemp(prefix='nokto-perf-')
  try:
    prepare(home, name); starts, r = [], {}
    for i in range(runs + 1): # the first launch only warms the disk cache
      p, win, ready, dims = launch(b, home, name)
      if i: starts.append((win, ready))
      if i == runs: time.sleep(settle); r = sample(p.pid, b, secs); r['window'] = dims
      quit_(p); time.sleep(.4)
    med = lambda k: round(statistics.median(x[k] for x in starts if x[k] is not None), 3) if any(x[k] is not None for x in starts) else None
    return dict(app=name, **r, window_s=med(0), prompt_s=med(1), size=size(b))
  finally: shutil.rmtree(home, ignore_errors=True)
if __name__ == '__main__':
  a = argparse.ArgumentParser(); a.add_argument('--app', action='append'); a.add_argument('--runs', type=int, default=5); a.add_argument('--settle', type=float, default=8); a.add_argument('--secs', type=float, default=15); a.add_argument('--attach', nargs=2); a.add_argument('--path'); a.add_argument('--out'); o = a.parse_args()
  subprocess.run(['swiftc', '-O', HERE + '/probe.swift', '-o', PROBE], check=True)
  res, skip = [], []
  if o.attach: pid = int(o.attach[0]); c = sh('/bin/ps', '-o', 'comm=', '-p', str(pid)).strip(); res.append(dict(app=o.attach[1], **sample(pid, c.split('/Contents/MacOS/')[0], o.secs)))
  else:
    for n in o.app or APPS:
      b = o.path or next((x for x in APPS[n] if os.path.exists(x)), None)
      if not b: skip.append(f'{n}: not installed'); continue
      if running(b): skip.append(f'{n}: already running, so it was left alone'); continue
      res.append(measure(n, b, o.runs, o.settle, o.secs))
  for r in res: print(json.dumps({**r, **{k: f'{r[k] / 1048576:.1f} MB' for k in ('memory', 'inside', 'size') if k in r}}))
  for s in skip: print('skipped', s)
  if o.out: json.dump(dict(at=time.strftime('%F %T'), results=res, skipped=skip), open(o.out, 'w'), indent=1)
