#!/usr/bin/env python3
"""Nokto next to other terminals, all from outside: the same Mac, shell and steps for each. Each gets an
empty home folder, but macOS keeps app preferences in the real account, so back those up first.

  perf/terminals.py --apps DIR --rounds 3 [--only name] [--out file]     DIR holds copies that are not in /Applications

Each round takes every app once, in a new order, so a busy moment does not hit one app only. An app that already runs is left alone.
Orca and Rex keep a background part running after they quit. It counts as their memory, and opening is timed with it running (window_s,
prompt_s) and without (cold_window_s, cold_prompt_s). Orca needs --orca, a home folder in which it has a project with an open terminal and
its shell set to HOME/zsh.
Printing is timed until the terminal has answered a question at the end, so nothing is still waiting in a buffer.
"""
import argparse, json, os, plistlib, random, shutil, signal, statistics, subprocess, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import measure as m
BENCH = r'''
import os, sys, time, tty, termios, json, select
H = os.environ['PERF_HOME']; fd = os.open('/dev/tty', os.O_RDWR); old = termios.tcgetattr(fd); tty.setraw(fd)
def put(b):
  v = memoryview(b)
  while v: v = v[os.write(fd, v[:65536]):]
def ask(limit=20):
  t = time.perf_counter(); put(b'\x1b[6n'); s = b''
  while not s.endswith(b'R'):
    if not select.select([fd], [], [], limit)[0]: return None
    s += os.read(fd, 64)
  return time.perf_counter() - t
def stage(n):
  while not os.path.exists(f'{H}/go-{n}'): time.sleep(.02)
def done(n, d): open(f'{H}/{n}.tmp', 'w').write(json.dumps(d)); os.rename(f'{H}/{n}.tmp', f'{H}/{n}.json')
C, R0 = map(int, os.environ['PERF_GRID'].split('x')); time.sleep(.5)
if os.get_terminal_size(fd) != (C, R0): put(b'\x1b[8;%d;%dt' % (R0, C)); time.sleep(1)
c, r = os.get_terminal_size(fd); done('grid', [c, r]); ask()
stage('ask'); a = []
for _ in range(200): x = ask(2); a.append(x); time.sleep(.01)
a = sorted(x * 1000 for x in a if x); done('ask', dict(mid=a[len(a) // 2], p95=a[int(len(a) * .95)], n=len(a)) if a else {})
log = ''.join(f'{i:>8} src/part{i % 97}.ts: the quick brown fox jumps over the lazy dog {i * 7919 % 100003}\r\n' for i in range(40000)).encode()
col = ''.join(f'\x1b[3{i % 8}m{i:>8}\x1b[0m src/part{i % 97}.ts: the quick brown fox jumps over \x1b[1mthe lazy dog\x1b[0m {i * 7919 % 100003}\r\n' for i in range(40000)).encode()
uni = ''.join(f'{i:>8} 日本語のテキスト → naïve café ✓ Привет мир 한국어 {i * 7919 % 100003}\r\n' for i in range(40000)).encode()
W, R = min(c, 150), min(r, 40); full = b''.join(b'\x1b[H' + b'\r\n'.join(b''.join(b'\x1b[38;2;%d;%d;%dm%c' % ((x * 3 + f * 9) % 256, (y * 7) % 256, (f * 5) % 256, 33 + (x + y + f) % 90) for x in range(W)) for y in range(R)) for f in range(20)) + b'\x1b[0m'
for n, b in (('log', log), ('color', col), ('unicode', uni), ('screen', full)):
  stage(n); put(b); ask(); t = time.perf_counter(); k = 0
  while time.perf_counter() - t < 2.5 and k < 4000: put(b); k += 1
  ok = ask(60); d = time.perf_counter() - t; done(n, dict(mb_s=len(b) * k / d / 1e6, sec=d, answered=ok is not None))
put(b'\x1b[2J\x1b[H'); termios.tcsetattr(fd, termios.TCSANOW, old)
'''
COLS, ROWS = 141, 41
def setup(home, name):
  if name == 'warp' and o.warp: shutil.copytree(o.warp, home, dirs_exist_ok=True, symlinks=True, ignore=lambda d, n: [x for x in n if not (os.path.islink(d + '/' + x) or os.path.isdir(d + '/' + x) or os.path.isfile(d + '/' + x))]) # past its welcome screens, which need a person
  pre = home + '/Library/Preferences'; os.makedirs(pre, exist_ok=True); os.makedirs(home + '/project', exist_ok=True); sh = home + '/zsh'
  open(home + '/.zshrc', 'w').write("PROMPT='%% '\nzmodload zsh/datetime\n_r() { add-zsh-hook -d precmd _r; print -r -- $EPOCHREALTIME > $PERF_HOME/ready; [[ -f $PERF_HOME/bench ]] && { if [[ $PERF_LATE ]]; then zmodload zsh/sched; sched +4 _late; else /usr/bin/python3 $PERF_HOME/bench.py; fi } }\n_late() { /usr/bin/python3 $PERF_HOME/type.py }\nautoload -Uz add-zsh-hook; add-zsh-hook precmd _r\n")
  open(home + '/type.py', 'w').write("import fcntl, os, termios\nf = os.open('/dev/tty', os.O_RDWR)\nfor c in f'/usr/bin/python3 {os.environ[\"PERF_HOME\"]}/bench.py\\r'.encode(): fcntl.ioctl(f, termios.TIOCSTI, bytes([c]))\n")
  open(home + '/bench.py', 'w').write(BENCH); open(sh, 'w').write(f'#!/bin/zsh -f\nexport HOME={home} ZDOTDIR={home} PERF_HOME={home} PERF_GRID={COLS}x{ROWS}; cd {home}/project; exec /bin/zsh -i\n'); os.chmod(sh, 0o755)
  dump = lambda n, d: plistlib.dump(d, open(f'{pre}/{n}.plist', 'wb'))
  if name == 'nokto':
    d = home + '/Library/Application Support/dev.rithik.nokto.native'; os.makedirs(d); json.dump(dict(frame=[60, 80, 1420, 860], pointed=True), open(d + '/settings.json', 'w'))
    open(home + '/project/a.txt', 'w').write('a\n'); subprocess.run(['git', 'init', '-q', home + '/project'], check=True)
  if name == 'cmux': os.makedirs(home + '/.config/ghostty'); open(home + '/.config/ghostty/config', 'w').write(f'command = direct:{sh}\nshell-integration = none\n')
  if name == 'terminal': dump('com.apple.Terminal', {'Default Window Settings': 'Perf', 'Startup Window Settings': 'Perf', 'Window Settings': {'Perf': dict(name='Perf', type='Window Settings', columnCount=COLS, rowCount=ROWS, CommandString=sh, RunCommandAsShell=False, ProfileCurrentVersion=2.07)}})
  if name == 'iterm2': dump('com.googlecode.iterm2', {'Default Bookmark Guid': 'P', 'New Bookmarks': [{'Name': 'Perf', 'Guid': 'P', 'Custom Command': 'Custom Shell', 'Command': sh, 'Columns': COLS, 'Rows': ROWS, 'Custom Directory': 'No'}], 'SUEnableAutomaticChecks': False, 'SUHasLaunchedBefore': True, 'PromptOnQuit': False, 'NoSyncTipsDisabled': True, 'NoSyncPermissionToShowTip': False})
  if name == 'warp': dump('dev.warp.Warp-Stable', {'HasAutoOpenedWelcomeFolder': 'true', 'TelemetryEnabled': 'false'})
def args(name, home):
  if name == 'ghostty': return [f'--window-width={COLS}', f'--window-height={ROWS}', '--window-save-state=never', '--auto-update=off', '--quit-after-last-window-closed=true', '--shell-integration=none', f'--command=direct:{home}/zsh']
  if name == 'orca': return ['--use-mock-keychain'] # an empty home has no keychain, and macOS would stop it with a question
  return [] if name == 'warp' else ['-ApplePersistenceIgnoreState', 'YES']
def procs(): return [(int(a), int(b), c) for a, b, c in (l.split(None, 2) for l in m.sh('/bin/ps', '-axo', 'pid=,ppid=,comm=').splitlines())]
def own(pid, b, home):
  """The app's processes, with those it runs on its own in the background."""
  h = home.removeprefix('/private') + '/Library/'; return sorted(set(m.split(pid, b)[0] if pid else []) | {p for p, _, c in procs() if c.startswith(b + '/') or h in c})
def stop(b, home, all_=False):
  """Ends the shells that outlive a quit, so the next start needs a new one. With all_, the background part too."""
  rex = home + '/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex'
  if os.path.exists(rex): # a session stays, empty, when only its shell ends
    run = lambda *x: subprocess.run([rex, '--autostart=false', *x], env=dict(os.environ, HOME=home), capture_output=True, text=True, timeout=10).stdout
    for x in run('session', 'list').splitlines()[1:]: run('kill', x.split()[0])
  mine = own(None, b, home); kids = {}; todo = list(mine); inside = []
  for p, pp, _ in procs(): kids.setdefault(pp, []).append(p)
  while todo:
    for k in kids.get(todo.pop(), []): todo.append(k); inside += [k] if k not in mine else []
  for p in inside + (mine if all_ else []):
    try: os.kill(p, signal.SIGKILL)
    except OSError: pass
def idle(): return int(next(l for l in m.sh('ioreg', '-c', 'IOHIDSystem').splitlines() if 'HIDIdleTime' in l).split('=')[1]) / 1e9
def prefs(name, home):
  if name != 'rex': return
  d = 'com.superlogical.rex'; subprocess.run(['defaults', 'delete', d], capture_output=True)
  for k, t, v in (('Onboarding.firstRun', '-string', 'done'), ('Workspace.terminalStartupCommand', '-string', home + '/zsh'), ('Shortcuts.newSessionSwapPrompt', '-string', 'asked'), ('Shortcuts.tabMoveArrowsPrompt', '-string', 'asked')): subprocess.run(['defaults', 'write', d, k, t, v], check=True)
def start(b, home, name):
  for f in ('ready',): 
    if os.path.exists(f'{home}/{f}'): os.remove(f'{home}/{f}')
  e = {k: os.environ[k] for k in ('USER', 'LOGNAME', 'TMPDIR') if k in os.environ}; e.update(HOME=home, CFFIXED_USER_HOME=home, ZDOTDIR=home, PERF_HOME=home, PERF_GRID=f'{COLS}x{ROWS}', SHELL='/bin/zsh', LANG='en_US.UTF-8', PATH='/usr/bin:/bin:/usr/sbin:/sbin')
  if name == 'warp': e['PERF_LATE'] = '1' # it sets up its shell first, so the test waits and is then typed in
  if name == 'nokto': e['NOKTO_PROJECT'] = home + '/project'
  t = time.time(); p = subprocess.Popen([m.exe(b)] + args(name, home), env=e, cwd=home, stdout=subprocess.DEVNULL, stderr=open(home + '/err', 'w'), start_new_session=True); w = m.probe('window', p.pid, 15).split()
  while time.time() - t < 20 and not (os.path.exists(home + '/ready') and os.path.getsize(home + '/ready')): time.sleep(.004)
  r = float(open(home + '/ready').read()) - t if os.path.exists(home + '/ready') else None; return p, (float(w[0]) - t if w else None), r, ('x'.join(w[1:]) if w else None)
def wait(f, s):
  end = time.time() + s
  while time.time() < end:
    if os.path.exists(f): return json.load(open(f))
    time.sleep(.05)
def one(name, b, launches, hold=0):
  keep = name == 'orca'; home = os.path.realpath(o.orca if keep else tempfile.mkdtemp(prefix='nokto-vs-', dir='/private/tmp' if name == 'rex' else None)); res = dict(app=name); began = time.time() # Rex's socket path has a length limit
  for f in ('bench', 'ready', 'grid.json', *(f'{x}{n}{y}' for n in ('ask', 'log', 'color', 'unicode', 'screen') for x, y in (('go-', ''), ('', '.json')))):
    if os.path.exists(f'{home}/{f}'): os.remove(f'{home}/{f}')
  try:
    setup(home, name); prefs(name, home)
    for cold in ((False, True) if name in ('orca', 'rex') else (False,)):
      starts = []
      for i in range(launches + (not cold)):
        p, w, r, dims = start(b, home, name)
        if i or cold: starts.append((w, r))
        time.sleep(.6); m.quit_(p); stop(b, home, cold); time.sleep(1 if name in ('orca', 'rex') else .3)
      for i, k in enumerate(('window_s', 'prompt_s')): res['cold_' * cold + k] = [x[i] for x in starts if x[i]]
    open(home + '/bench', 'w').close(); p, w, r, dims = start(b, home, name); res['window'] = dims
    try:
      res['grid'] = wait(home + '/grid.json', 15)
      if not res['grid']: res['failed'] = 'the shell never started'; time.sleep(hold); return res
      if name in ('terminal', 'rex'): subprocess.run(['open', b]) # they do not always come to the front by themselves
      time.sleep(8); l = own(p.pid, b, home); c0, w0 = m.cpu(l); t = time.time(); time.sleep(8); c1, w1 = m.cpu(l); d = time.time() - t; l = own(p.pid, b, home); res.update(idle_mb=m.mem(l) / 1048576, idle_cpu=round((c1 - c0) / d * 100, 2), wakeups=round((w1 - w0) / d, 1), processes=len(l)); peak = 0
      for n in ('ask', 'log', 'color', 'unicode', 'screen'):
        open(f'{home}/go-{n}', 'w').close(); end = time.time() + 75; d = None
        while time.time() < end and d is None:
          d = wait(f'{home}/{n}.json', .1)
          if n == 'color' and d is None: res['covered'] = int(m.probe('covered', p.pid) or -1)
          if n != 'ask': peak = max(peak, m.mem(own(p.pid, b, home)) / 1048576)
        res[n] = d
      time.sleep(8); res.update(peak_mb=peak, after_mb=m.mem(own(p.pid, b, home)) / 1048576); m.crashed(p, res)
    finally: m.quit_(p); stop(b, home, True); res['untouched'] = idle() > time.time() - began
    return res
  finally:
    for l in m.sh('/bin/ps', '-axo', 'pid=,command=').splitlines(): # iTerm2 leaves its shells behind on purpose
      if home.removeprefix('/private') + '/' in l and int(l.split()[0]) != os.getpid():
        try: os.kill(int(l.split()[0]), signal.SIGKILL)
        except OSError: pass
    if not keep: shutil.rmtree(home, ignore_errors=True)
if __name__ == '__main__':
  a = argparse.ArgumentParser(); a.add_argument('--apps', default='/Applications'); a.add_argument('--rounds', type=int, default=1); a.add_argument('--launches', type=int, default=3); a.add_argument('--only', action='append'); a.add_argument('--out'); a.add_argument('--warp', help='a home folder in which Warp is already set up'); a.add_argument('--orca', help='a home folder in which Orca is already set up'); a.add_argument('--hold', type=float, default=0); o = a.parse_args()
  subprocess.run(['swiftc', '-O', m.HERE + '/probe.swift', '-o', m.PROBE], check=True); D = [o.apps, '/Applications', '/System/Applications/Utilities']; F = dict(nokto='Nokto', ghostty='Ghostty', cmux='cmux', warp='Warp', iterm2='iTerm', terminal='Terminal', orca='Orca', rex='Rex'); apps = {}
  for n, f in F.items():
    if o.only and n not in o.only or n == 'orca' and not o.orca: continue
    b = next((f'{d}/{f}.app' for d in D if os.path.exists(f'{d}/{f}.app')), None)
    if not b or m.running(b): print('skipped', n, 'running' if b else 'not installed'); continue
    apps[n] = b
  for i in range(o.rounds):
    l = list(apps); random.shuffle(l)
    for n in l:
      for _ in range(3): # under another window an app may draw less, so that does not count
        got = one(n, apps[n], o.launches, o.hold)
        if got.get('covered', 0) < 10: break
      r = dict(got, round=i, load=os.getloadavg()[0], size_mb=m.size(apps[n]) / 1048576); print(json.dumps(r), flush=True)
      if o.out: open(o.out, 'a').write(json.dumps(r) + '\n')
