// On the server. nokto-keep join ID FROM COLS ROWS [FOLDER]: brings the pipe of ssh together with one terminal, and starts that terminal when there is none.
// Every terminal has a process of its own that goes on when the connection ends. It keeps what was printed last in memory, and nothing on disk.
// It opens no port. Its socket is in ~/.nokto/run, where only this user can go.
#if !defined(__APPLE__)
#define _GNU_SOURCE
#endif
#include "far.h"
#include "marks.h"
#include <dirent.h>
#include <fcntl.h>
#include <poll.h>
#include <pwd.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#ifdef __APPLE__
#include <libproc.h>
#include <sys/sysctl.h>
#include <util.h>
#else
#include <pty.h>
#endif

enum { ROOM = 4 << 20, LAG = 1 << 20, CHUNK = 16384 };
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (double)t.tv_sec + (double)t.tv_nsec / 1e9; }

// ---- what was printed ----

static uint8_t *ring; static size_t start, len; static uint64_t total; // `total` counts every byte since the terminal began
static uint64_t first(void) { return total - len; }

/// The modes that programs had set before the oldest byte that is still here. Without them a program that began long ago would come back without its mouse or its second screen.
static struct { int n; uint8_t on; } modes[64]; static int modeCount; static int keys[16], keyCount; static uint8_t part[64]; static size_t partLen;
static void setMode(int n, int on) { for (int i = 0; i < modeCount; i++) if (modes[i].n == n) { modes[i].on = (uint8_t)on; return; } if (modeCount < 64) { modes[modeCount].n = n; modes[modeCount++].on = (uint8_t)on; } }
static void sequence(const uint8_t *s, size_t n) {
  if (n < 3) return; char mark = (char)s[0], end = (char)s[n - 1]; int v = 0, has = 0;
  if (mark == '?' && (end == 'h' || end == 'l')) { for (size_t i = 1; i < n; i++) { if (s[i] >= '0' && s[i] <= '9' && v < 100000) { v = v * 10 + s[i] - '0'; has = 1; } else { if (has) setMode(v, end == 'h'); v = 0; has = 0; } } }
  else if (end == 'u' && (mark == '>' || mark == '<')) { for (size_t i = 1; i < n - 1 && s[i] >= '0' && s[i] <= '9' && v < 1000; i++) v = v * 10 + s[i] - '0'; if (mark == '>') { if (keyCount < 16) keys[keyCount++] = v; } else { if (!v) v = 1; keyCount = v > keyCount ? 0 : keyCount - v; } }
}
static void forget(const uint8_t *b, size_t n) {
  for (size_t i = 0; i < n; i++) { uint8_t c = b[i];
    if (c == 27) { part[0] = 27; partLen = 1; } else if (partLen == 1) { if (c == '[') part[partLen++] = c; else { if (c == 'c') modeCount = keyCount = 0; partLen = 0; } }
    else if (partLen) { if (partLen < sizeof part) part[partLen++] = c; else { partLen = 0; continue; } if (c >= 0x40 && c <= 0x7e) { sequence(part + 2, partLen - 2); partLen = 0; } } }
}
static size_t before(uint8_t *out, size_t most) {
  size_t n = 0; for (int i = 0; i < modeCount && n + 16 < most; i++) n += (size_t)snprintf((char *)out + n, most - n, "\033[?%d%c", modes[i].n, modes[i].on ? 'h' : 'l');
  for (int i = 0; i < keyCount && n + 16 < most; i++) n += (size_t)snprintf((char *)out + n, most - n, "\033[>%du", keys[i]);
  return n;
}
static void keep(const uint8_t *b, size_t n) {
  if (len + n > ROOM) { size_t cut = len + n - ROOM + ROOM / 8; if (cut > len) cut = len; uint8_t *p = ring + start + cut, *nl = memchr(p, '\n', len - cut); if (nl) cut = (size_t)(nl + 1 - (ring + start)); forget(ring + start, cut); start += cut; len -= cut; }
  if (start + len + n > ROOM * 2) { memmove(ring, ring + start, len); start = 0; }
  memcpy(ring + start + len, b, n); len += n; total += n;
}

// ---- what runs ----

static size_t text(char *out, size_t at, size_t most, const char *s, size_t n) { if (at + n + 1 > most) return at; memcpy(out + at, s, n); return at + n; }
#ifdef __APPLE__
static size_t argsOf(pid_t p, char *out, size_t at, size_t most) {
  int mib[3] = {CTL_KERN, KERN_PROCARGS2, p}; static char b[1 << 20]; size_t n = sizeof b; if (sysctl(mib, 3, b, &n, NULL, 0) || n < 5) return at; int c; memcpy(&c, b, 4); size_t i = 4; while (i < n && b[i]) i++; while (i < n && !b[i]) i++;
  for (int k = 0; k < c && k < 4 && i < n; k++) { size_t l = strnlen(b + i, n - i); if (k) at = text(out, at, most, "\x1f", 1); at = text(out, at, most, b + i, l > 300 ? 300 : l); i += l + 1; } return at;
}
static size_t folderOf(pid_t p, char *out, size_t most) { struct proc_vnodepathinfo v; if (proc_pidinfo(p, PROC_PIDVNODEPATHINFO, 0, &v, sizeof v) <= 0) return 0; return text(out, 0, most, v.pvi_cdir.vip_path, strlen(v.pvi_cdir.vip_path)); }
static int groupOf(pid_t g, pid_t *l, int most) { int n = proc_listpids(PROC_PGRP_ONLY, (uint32_t)g, l, (int)sizeof(pid_t) * most); return n > 0 ? n / (int)sizeof(pid_t) : 0; }
#else
static size_t argsOf(pid_t p, char *out, size_t at, size_t most) {
  char f[64], b[1400]; snprintf(f, sizeof f, "/proc/%d/cmdline", p); int d = open(f, O_RDONLY | O_CLOEXEC); if (d < 0) return at; ssize_t n = read(d, b, sizeof b - 1); close(d); if (n <= 0) return at; b[n] = 0;
  size_t i = 0; for (int k = 0; k < 4 && i < (size_t)n; k++) { size_t l = strlen(b + i); if (k) at = text(out, at, most, "\x1f", 1); at = text(out, at, most, b + i, l > 300 ? 300 : l); i += l + 1; } return at;
}
static size_t folderOf(pid_t p, char *out, size_t most) { char f[64]; snprintf(f, sizeof f, "/proc/%d/cwd", p); ssize_t n = readlink(f, out, most - 1); return n > 0 ? (size_t)n : 0; }
static int groupOf(pid_t g, pid_t *l, int most) {
  DIR *d = opendir("/proc"); struct dirent *e; int n = 0; if (!d) { l[0] = g; return 1; }
  while (n < most && (e = readdir(d))) { int p = atoi(e->d_name); if (p <= 0) continue; char f[64], b[512]; snprintf(f, sizeof f, "/proc/%d/stat", p); int h = open(f, O_RDONLY | O_CLOEXEC); if (h < 0) continue; ssize_t k = read(h, b, sizeof b - 1); close(h); if (k <= 0) continue; b[k] = 0; char *q = strrchr(b, ')'), s; int up, gr; if (q && sscanf(q + 1, " %c %d %d", &s, &up, &gr) == 3 && gr == g) l[n++] = p; }
  closedir(d); return n;
}
#endif
/// The number of the program in front, the shell's folder, and the words of each program in front. Empty when the shell itself waits for you.
static size_t looks(int tty, pid_t shell, char *out, size_t most) {
  pid_t g = tcgetpgrp(tty), l[32]; size_t n = (size_t)snprintf(out, most, "%d", g == shell ? 0 : g) + 1; n += folderOf(g > 0 && g != shell ? g : shell, out + n, most - n - 1); out[n++] = 0; if (g <= 0 || g == shell) return n;
  int c = groupOf(g, l, 32); for (int i = 0; i < c; i++) for (int k = i + 1; k < c; k++) if (l[k] < l[i]) { pid_t t = l[i]; l[i] = l[k]; l[k] = t; }
  for (int i = 0; i < c && i < 8 && n + 1300 < most; i++) { n = argsOf(l[i], out, n, most - 1); out[n++] = 0; } return n;
}

// ---- one terminal ----

typedef struct { int fd; FarIn in; uint64_t sent; uint8_t out[FAR_MOST + 4096]; size_t at, n; double heard, moved; int greeted, ended; } Client;
static Client who = {.fd = -1};
static int add(char kind, const void *b, uint32_t n) { if (who.n + FAR_HEAD + n > sizeof who.out) return 0; if (who.n == who.at) who.moved = now(); who.out[who.n] = (uint8_t)kind; far_put(who.out + who.n + 1, n, 4); if (n) memcpy(who.out + who.n + FAR_HEAD, b, n); who.n += FAR_HEAD + n; return 1; }
static void part_(void) { if (who.fd >= 0) close(who.fd); who.fd = -1; who.n = who.at = 0; who.in.n = 0; }
static void size(int tty, int c, int r) { struct winsize w = {(unsigned short)r, (unsigned short)c, 0, 0}; if (c > 0 && r > 0) ioctl(tty, TIOCSWINSZ, &w); }

/// Sets the shell up to tell about its commands. Everything about it is in the environment and in one file of ours. When anything is missing, the shell starts as it is.
static void marks(const char *name) {
  if (!strcmp(name, "bash")) { const char *p = getenv("PROMPT_COMMAND"); if (p && *p) return; setenv("NOKTO_BASH", MARKS_BASH, 1); setenv("PROMPT_COMMAND", MARKS_FIRST, 1); return; }
  const char *h = getenv("HOME"), *z = getenv("ZDOTDIR"); char d[1024], f[1100], t[1120]; if (strcmp(name, "zsh") || !h || snprintf(d, sizeof d, "%s/.nokto/shell", h) >= (int)sizeof d) return;
  mkdir(d, 0700); snprintf(f, sizeof f, "%s/.zshenv", d); snprintf(t, sizeof t, "%s.%d", f, (int)getpid()); int o = open(t, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600); if (o < 0) return;
  int good = far_all(o, MARKS_ZSH, sizeof MARKS_ZSH - 1); if (close(o) || !good || rename(t, f)) { unlink(t); return; } if (z && *z) setenv("NOKTO_ZD", z, 1); setenv("ZDOTDIR", d, 1);
}
static void terminal(int door, const char *path, const char *folder, int cols, int rows) {
  struct winsize w = {(unsigned short)rows, (unsigned short)cols, 0, 0}; int tty; struct passwd *me = getpwuid(getuid()); const char *sh = getenv("SHELL"); if (!sh || !*sh) sh = me && me->pw_shell && *me->pw_shell ? me->pw_shell : "/bin/sh"; pid_t shell = forkpty(&tty, NULL, NULL, &w); if (shell < 0) _exit(1);
  if (!shell) {
    signal(SIGPIPE, SIG_DFL); signal(SIGHUP, SIG_DFL); signal(SIGINT, SIG_DFL); signal(SIGCHLD, SIG_DFL); if (!folder || !*folder || chdir(folder)) { const char *h = getenv("HOME"); if (!h || chdir(h)) { if (chdir("/")) _exit(1); } }
    setenv("TERM", "xterm-256color", 1); setenv("COLORTERM", "truecolor", 1); setenv("TERM_PROGRAM", "Nokto", 1); const char *n = strrchr(sh, '/'); char name[128]; snprintf(name, sizeof name, "-%s", n ? n + 1 : sh); marks(name + 1); execl(sh, name, (char *)NULL); execl("/bin/sh", "-sh", (char *)NULL); _exit(127);
  }
  fcntl(tty, F_SETFD, FD_CLOEXEC); fcntl(tty, F_SETFL, O_NONBLOCK); fcntl(door, F_SETFL, O_NONBLOCK); if (!(ring = malloc(ROOM * 2))) _exit(1);
  static uint8_t b[65536]; static char was[12000], is[12000]; size_t wasLen = 0; int code = -1, wantC = cols, wantR = rows, fresh = 1; double lookAt = now() + 0.3, again = 0, over = 0;
  for (;;) {
    double t = now(); int busy = who.fd >= 0 && who.greeted && total - who.sent > LAG;
    // What is still in the way goes first, then what was printed. A message is never cut in two by another one.
    if (who.fd >= 0 && who.greeted && who.at == who.n) { who.at = who.n = 0; if (who.sent < first()) { uint8_t s[8], m[2048]; who.sent = first(); far_put(s, who.sent, 8); add('s', s, 8); size_t k = before(m, sizeof m); if (k) add('m', m, (uint32_t)k); again = t + 0.15; size(tty, wantC, wantR > 1 ? wantR - 1 : 1); }
      while (who.sent < total && who.n + FAR_HEAD + CHUNK < FAR_MOST) { size_t k = (size_t)(total - who.sent); if (k > CHUNK) k = CHUNK; add('o', ring + start + (who.sent - first()), (uint32_t)k); who.sent += k; }
      if (tty < 0 && who.sent == total && !who.ended) { uint8_t c = (uint8_t)code; who.ended = add('x', &c, 1); } }
    struct pollfd p[3] = {{door, POLLIN, 0}, {who.fd, (short)(POLLIN | (who.at < who.n ? POLLOUT : 0)), 0}, {busy ? -1 : tty, POLLIN, 0}};
    double next = t + 30; if (lookAt && lookAt < next) next = lookAt; if (again && again < next) next = again; if (who.at < who.n && t + 1 < next) next = t + 1; int ms = (int)((next - t) * 1000) + 1;
    int got = poll(p, 3, ms < 1 ? 1 : ms); if (got < 0 && errno != EINTR) _exit(1); if (got < 0) continue; t = now();
    if (p[0].revents) { int c = accept(door, NULL, NULL); if (c >= 0) { fcntl(c, F_SETFD, FD_CLOEXEC); fcntl(c, F_SETFL, O_NONBLOCK); part_(); who.fd = c; who.heard = who.moved = t; who.greeted = who.ended = 0; continue; } }
    if (who.fd >= 0 && p[1].revents & POLLOUT) { ssize_t k = write(who.fd, who.out + who.at, who.n - who.at); if (k > 0) { who.at += (size_t)k; who.moved = t; } else if (k < 0 && errno != EAGAIN && errno != EINTR) part_(); if (who.ended && who.at == who.n) { usleep(200000); unlink(path); _exit(0); } }
    if (who.fd >= 0 && p[1].revents & (POLLIN | POLLHUP | POLLERR)) {
      ssize_t k = read(who.fd, who.in.b + who.in.n, sizeof who.in.b - who.in.n);
      if (k > 0) { who.in.n += (size_t)k; who.heard = t; size_t at = 0; char kind; uint8_t *d; uint32_t n; int r;
        while ((r = far_next(&who.in, &at, &kind, &d, &n)) > 0) {
          if (kind == 'J' && n == 12) { uint64_t from = far_get(d, 8); uint8_t h[17]; if (from > total) from = 0; who.sent = from; if (from < first()) from = first(); far_put(h, who.sent, 8); far_put(h + 8, total, 8); h[16] = (uint8_t)fresh; fresh = 0; who.greeted = 1; add('h', h, 17); wantC = (int)far_get(d + 8, 2); wantR = (int)far_get(d + 10, 2); size(tty, wantC, wantR); if (wasLen) add('f', was, (uint32_t)wasLen); }
          else if (kind == 'i' && tty >= 0) { size_t o = 0; for (int tries = 0; o < n && tries < 400;) { ssize_t q = write(tty, d + o, n - o); if (q > 0) o += (size_t)q; else if (errno == EAGAIN || errno == EINTR) { tries++; ssize_t e = read(tty, b, sizeof b); if (e > 0) keep(b, (size_t)e); else usleep(5000); } else break; } if (!lookAt) lookAt = t + 0.25; }
          else if (kind == 'r' && n == 4) { wantC = (int)far_get(d, 2); wantR = (int)far_get(d + 2, 2); size(tty, wantC, wantR); }
          else if (kind == 'p') add('p', NULL, 0);
          else if (kind == 'q') { kill(-shell, SIGHUP); kill(shell, SIGHUP); if (tty >= 0) { pid_t g = tcgetpgrp(tty); if (g > 0 && g != shell) kill(-g, SIGHUP); } unlink(path); _exit(0); } }
        far_done(&who.in, at); if (r < 0) part_();
      } else if (k == 0 || (errno != EAGAIN && errno != EINTR)) part_();
    }
    if (tty >= 0 && p[2].revents) for (int i = 0; i < 8; i++) { ssize_t k = read(tty, b, sizeof b); if (k > 0) { keep(b, (size_t)k); if (!lookAt) lookAt = t + 0.5; if (k < 1024) break; } else { if (k == 0 || (errno != EAGAIN && errno != EINTR)) { int s = 0; close(tty); tty = -1; waitpid(shell, &s, 0); code = WIFEXITED(s) ? WEXITSTATUS(s) : 128 + WTERMSIG(s); over = t; } break; } }
    // Nobody looks when nothing was typed or printed, so a quiet terminal costs nothing.
    if (tty >= 0 && lookAt && t >= lookAt) { lookAt = 0; size_t n = looks(tty, shell, is, sizeof is); if (n != wasLen || memcmp(is, was, n)) { memcpy(was, is, n); wasLen = n; if (who.fd >= 0 && who.greeted) add('f', was, (uint32_t)n); } }
    if (again && t >= again) { again = 0; if (tty >= 0) size(tty, wantC, wantR); }
    // A connection that broke without a word: it must not hold up the programs.
    if (who.fd >= 0 && (t - who.heard > 90 || (who.at < who.n && t - who.moved > 20))) part_();
    if (tty < 0 && who.fd < 0 && t - over > 86400) { unlink(path); _exit(0); }
  }
}

// ---- the way in ----

static int places(void) { const char *h = getenv("HOME"); if (!h || chdir(h)) return 0; umask(077); mkdir(".nokto", 0700); mkdir(".nokto/run", 0700); struct stat s; return !chdir(".nokto/run") && !stat(".", &s) && s.st_uid == getuid() && !(s.st_mode & 077); }
static int fine(const char *s) { size_t n = strlen(s); if (!n || n > 40) return 0; for (; *s; s++) if (!((*s >= 'a' && *s <= 'z') || (*s >= 'A' && *s <= 'Z') || (*s >= '0' && *s <= '9') || *s == '-')) return 0; return 1; }
/// The folder is changed to the one with the sockets first, because a socket has room for only about a hundred letters.
static int reach(const char *id) { struct sockaddr_un a = {0}; a.sun_family = AF_UNIX; memcpy(a.sun_path, id, strlen(id) + 1); int c = socket(AF_UNIX, SOCK_STREAM, 0); if (c >= 0 && connect(c, (struct sockaddr *)&a, sizeof a)) { int e = errno; close(c); errno = e; return -1; } return c; }
static int begin(const char *id, const char *folder, int cols, int rows) {
  struct sockaddr_un a = {0}; a.sun_family = AF_UNIX; memcpy(a.sun_path, id, strlen(id) + 1); unlink(id); int door = socket(AF_UNIX, SOCK_STREAM, 0); if (door < 0 || bind(door, (struct sockaddr *)&a, sizeof a) || listen(door, 4)) return 0;
  pid_t p = fork(); if (p < 0) return 0; if (p) { close(door); waitpid(p, NULL, 0); return 1; }
  // Twice, and in a session of its own: the end of ssh must not end it.
  setsid(); if (fork()) _exit(0); signal(SIGHUP, SIG_IGN); signal(SIGPIPE, SIG_IGN); signal(SIGINT, SIG_IGN); fcntl(door, F_SETFD, FD_CLOEXEC); int n = open("/dev/null", O_RDWR); for (int i = 0; i < 3; i++) dup2(n, i); for (int i = 3; i < 64; i++) if (i != door) close(i); terminal(door, id, folder, cols, rows); _exit(0);
}
static char *unhex(const char *s) { size_t n = strlen(s) / 2; char *o = malloc(n + 1); unsigned v; if (!o) return NULL; for (size_t i = 0; i < n; i++) { if (sscanf(s + i * 2, "%2x", &v) != 1) { free(o); return NULL; } o[i] = (char)v; } o[n] = 0; return o; }

int nk_join(int n, char **a) {
  if (n < 6 || !fine(a[2]) || !places()) return 3; signal(SIGPIPE, SIG_IGN); uint64_t from = strtoull(a[3], NULL, 10); int cols = atoi(a[4]), rows = atoi(a[5]); if (cols < 1 || cols > 2000) cols = 80; if (rows < 1 || rows > 2000) rows = 24;
  int c = reach(a[2]); if (c < 0) { if (errno != ENOENT && errno != ECONNREFUSED) return 4; char *f = n > 6 ? unhex(a[6]) : NULL; if (!begin(a[2], f, cols, rows)) return 4; free(f); from = 0; if ((c = reach(a[2])) < 0) return 4; }
  uint8_t j[12]; far_put(j, from, 8); far_put(j + 8, (uint64_t)cols, 2); far_put(j + 10, (uint64_t)rows, 2); if (!far_all(1, FAR_HELLO, strlen(FAR_HELLO)) || !far_send(c, 'J', j, 12)) return 4;
  static uint8_t b[65536]; struct pollfd p[2] = {{0, POLLIN, 0}, {c, POLLIN, 0}};
  for (;;) { if (poll(p, 2, -1) < 0) { if (errno == EINTR) continue; return 1; } for (int i = 0; i < 2; i++) if (p[i].revents) { ssize_t k = read(p[i].fd, b, sizeof b); if (k > 0) { if (!far_all(i ? 1 : c, b, (size_t)k)) return 0; } else if (k == 0 || errno != EINTR) return 0; } }
}
/// Ends a terminal without looking at it.
int nk_end(const char *id) { if (!fine(id) || !places()) return 3; int c = reach(id); if (c < 0) return 0; uint8_t j[12] = {0}; far_put(j + 8, 80, 2); far_put(j + 10, 24, 2); return far_send(c, 'q', NULL, 0) ? (usleep(100000), 0) : 1; }
/// The terminals that run here, one in each line.
int nk_list(void) { if (!places()) return 3; DIR *d = opendir("."); struct dirent *e; if (!d) return 3; while ((e = readdir(d))) { if (!fine(e->d_name)) continue; int c = reach(e->d_name); if (c < 0) { if (errno == ECONNREFUSED) unlink(e->d_name); continue; } close(c); puts(e->d_name); } closedir(d); return 0; }
