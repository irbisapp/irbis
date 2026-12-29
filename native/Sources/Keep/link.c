// On the Mac, in a tab: nokto-keep link SERVER ID [FOLDER]. Runs your own ssh, so your keys, your config and your passwords stay with it.
// When the connection breaks, it connects again and goes on at the byte where it stopped. What you type meanwhile goes nowhere.
#ifdef __APPLE__
#include "far.h"
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (double)t.tv_sec + (double)t.tv_nsec / 1e9; }
static int bell[2]; static void rang(int s) { char c = (char)s; int e = errno; (void)!write(bell[1], &c, 1); errno = e; }
static struct termios cooked; static int isRaw = 0; static const char *server, *room, *key; static char target[320], place[64], control[90];
static void raw(int on) { if (on == isRaw) return; struct termios t = cooked; if (on) cfmakeraw(&t); tcsetattr(0, TCSADRAIN, &t); isRaw = on; }
static void out(const char *s) { far_all(1, s, strlen(s)); }

/// Tells Nokto how it stands. The key is only known to Nokto and to this program, so nothing that is printed on the server can pretend to be this.
static void tell(const char *what, const char *v) { char b[1024]; if (!key) return; snprintf(b, sizeof b, "\033]633;N;%s;%s;%s\a", key, what, v); out(b); }
static void tellMore(const uint8_t *d, size_t n) {
  static const char l[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"; char *b = malloc(n * 4 / 3 + 200); if (!b || !key) { free(b); return; } size_t o = (size_t)snprintf(b, 200, "\033]633;N;%s;runs;", key);
  for (size_t i = 0; i < n; i += 3) { uint32_t v = (uint32_t)d[i] << 16 | (i + 1 < n ? (uint32_t)d[i + 1] << 8 : 0) | (i + 2 < n ? d[i + 2] : 0); b[o++] = l[v >> 18]; b[o++] = l[v >> 12 & 63]; b[o++] = i + 1 < n ? l[v >> 6 & 63] : '='; b[o++] = i + 2 < n ? l[v & 63] : '='; } b[o++] = 7; far_all(1, b, o); free(b);
}

// ---- ssh ----

static pid_t ssh = 0; static int pipeIn = -1, words = -1;
static int fineServer(const char *s) { size_t n = strlen(s); if (!n || n > 255 || *s == '-') return 0; for (; *s; s++) if (!((*s >= 'a' && *s <= 'z') || (*s >= 'A' && *s <= 'Z') || (*s >= '0' && *s <= '9') || strchr("._-@:[]%", *s))) return 0; return 1; }
/// One connection for all tabs of a server, so a password is asked once. It stays for two minutes after the last one.
static void options(char **v, int *n, int quiet) {
  v[(*n)++] = "ssh"; v[(*n)++] = "-o"; v[(*n)++] = "ControlMaster=auto"; v[(*n)++] = "-o"; v[(*n)++] = control; v[(*n)++] = "-o"; v[(*n)++] = "ControlPersist=120"; v[(*n)++] = "-o"; v[(*n)++] = "ServerAliveInterval=15"; v[(*n)++] = "-o"; v[(*n)++] = "ServerAliveCountMax=3"; v[(*n)++] = "-o"; v[(*n)++] = "ConnectTimeout=15";
  if (quiet) { v[(*n)++] = "-o"; v[(*n)++] = "BatchMode=yes"; }
}
/// Quiet tries never ask anything, and what ssh says goes into `words` and not over your screen.
static int start(const char *command, int quiet, int from) {
  char *v[24]; int n = 0, s[2], e[2] = {-1, -1}; options(v, &n, quiet); v[n++] = "-T"; v[n++] = target; v[n++] = (char *)command; v[n] = NULL; if (socketpair(AF_UNIX, SOCK_STREAM, 0, s)) return 0; if (quiet && pipe(e)) { close(s[0]); close(s[1]); return 0; }
  ssh = fork(); if (ssh < 0) return 0;
  if (!ssh) { sigset_t none; sigemptyset(&none); sigprocmask(SIG_SETMASK, &none, NULL); for (int i = 1; i < 32; i++) signal(i, SIG_DFL); dup2(from >= 0 ? from : s[1], 0); dup2(s[1], 1); if (quiet) dup2(e[1], 2); for (int i = 3; i < 64; i++) close(i); execvp("ssh", v); _exit(127); }
  close(s[1]); if (quiet) close(e[1]); if (words >= 0) close(words); words = e[0]; if (words >= 0) fcntl(words, F_SETFL, O_NONBLOCK); pipeIn = s[0]; return 1;
}
static int finish(int force) {
  if (pipeIn >= 0) close(pipeIn); pipeIn = -1; int s = 0; if (ssh <= 0) return -1; if (force) kill(ssh, SIGTERM);
  for (int i = 0; i < 100; i++) { pid_t p = waitpid(ssh, &s, WNOHANG); if (p == ssh) { ssh = 0; return WIFEXITED(s) ? WEXITSTATUS(s) : -1; } if (i == 60) kill(ssh, SIGKILL); usleep(20000); } ssh = 0; return -1;
}
/// The shared connection is dead too, and a new one would wait for it.
static void hangup(void) { pid_t p = fork(); if (!p) { char *v[] = {"ssh", "-O", "exit", "-o", control, target, NULL}; int n = open("/dev/null", O_RDWR); for (int i = 0; i < 3; i++) dup2(n, i); execvp("ssh", v); _exit(127); } int s; if (p > 0) for (int i = 0; i < 100; i++) { if (waitpid(p, &s, WNOHANG) == p) return; usleep(20000); } if (p > 0) kill(p, SIGKILL); }

/// The last line that ssh wrote, without what does not belong on a screen.
static void said(char *b, size_t most) {
  b[0] = 0; char t[4096]; ssize_t n = words >= 0 ? read(words, t, sizeof t - 1) : 0; if (n <= 0) return; t[n] = 0; char *last = NULL; for (char *l = strtok(t, "\r\n"); l; l = strtok(NULL, "\r\n")) if (*l) last = l; if (!last) return;
  size_t o = 0; for (; *last && o + 1 < most; last++) if ((uint8_t)*last >= 32 && *last != 127 && *last != ';') b[o++] = *last; b[o] = 0;
}

// ---- the helper on the server ----

static int wait_(void) { for (;;) { struct pollfd p[2] = {{0, POLLIN, 0}, {bell[0], POLLIN, 0}}; if (poll(p, 2, -1) < 0) { if (errno == EINTR) continue; return -1; } char c; if (p[1].revents) { if (read(bell[0], &c, 1) == 1 && c != SIGWINCH) return -1; continue; } ssize_t n = read(0, &c, 1); return n == 1 ? (uint8_t)c : -1; } }
/// Runs one command there, with a file as its input when there is one, and keeps what it says.
static int captured(const char *command, int from, char *b, size_t most) { size_t n = 0; ssize_t k; char rest[512]; if (!start(command, 0, from)) return 0; shutdown(pipeIn, SHUT_WR); while ((k = n + 1 < most ? read(pipeIn, b + n, most - 1 - n) : read(pipeIn, rest, sizeof rest)) > 0) if (n + 1 < most) n += (size_t)k; b[n] = 0; return finish(0) == 0; }
/// The file for this kind of server, next to Nokto.
static int helperFor(const char *u, char *path, size_t most) {
  char me[1024], real[1024]; uint32_t n = sizeof me; if (_NSGetExecutablePath(me, &n) || !realpath(me, real)) return 0; char *s = strrchr(real, '/'); if (!s) return 0;
  if (strstr(u, "Darwin arm64")) { snprintf(path, most, "%s", real); return !access(path, R_OK); } *s = 0; const char *k = strstr(u, "Linux x86_64") ? "x86_64" : strstr(u, "Linux aarch64") || strstr(u, "Linux arm64") ? "aarch64" : NULL; if (!k) return 0;
  snprintf(path, most, "%s/../Resources/servers/keep-%s", real, k); return !access(path, R_OK);
}
/// Asks first, unless you said yes on this server before and only the version is new. 1: it is there now. 0: go on without it. -1: stop.
static int install(void) {
  char b[2048], u[4096], path[1100]; struct stat st; int had = captured("/bin/sh -c 'for f in ~/.nokto/keep-[0-9]; do test -x \"$f\" && echo nokto-had; done; true'", -1, u, sizeof u) && strstr(u, "nokto-had"); raw(1);
  if (!had) { snprintf(b, sizeof b, "\r\nNokto keeps terminals running on \033[1m%s\033[0m with a small helper: one file, ~/" FAR_FILE ".\r\nIt needs no admin rights, opens no port, and deleting the file removes it.\r\n\r\n  \033[1mReturn\033[0m  Add it\r\n  \033[1mS\033[0m       Connect without it. Then a broken connection ends what runs.\r\n\r\n", server); out(b); tell("state", "ask"); int c; do c = wait_(); while (c > 0 && c != 13 && c != 's' && c != 'S' && c != 3 && c != 4); if (c == 's' || c == 'S') return 0; if (c != 13) return -1; } raw(0);
  if (!captured("uname -sm", -1, u, sizeof u)) { out("The server did not say what it is.\r\n"); return -1; }
  if (!helperFor(u, path, sizeof path)) { char *e = u + strcspn(u, "\r\n"); *e = 0; snprintf(b, sizeof b, "Nokto has no helper for this kind of server (%.60s). It connects without it.\r\n\r\n", u); out(b); return 0; }
  int f = open(path, O_RDONLY | O_CLOEXEC); if (f < 0 || fstat(f, &st)) return -1; snprintf(b, sizeof b, "%s (%lld KB)\r\n", had ? "Updating Nokto's helper" : "Adding it", (long long)(st.st_size + 1023) / 1024); out(b);
  int good = captured("/bin/sh -c 'umask 077; mkdir -p ~/.nokto && cat > ~/" FAR_FILE ".new && chmod 700 ~/" FAR_FILE ".new && mv ~/" FAR_FILE ".new ~/" FAR_FILE "'", f, u, sizeof u); close(f); if (!good) { out("The file could not be written there.\r\n"); return -1; } return 1;
}
static void plain(void) { raw(0); tell("state", "plain"); char *v[24]; int n = 0; options(v, &n, 0); v[n++] = "-t"; v[n++] = target; v[n] = NULL; for (int i = 1; i < 32; i++) signal(i, SIG_DFL); execvp("ssh", v); _exit(127); }

// ---- one connection ----

enum { ENDED, BROKEN, ABSENT, REFUSED, LEAVE, CLOSE };
static uint64_t seen = 0; static int code = 0;
/// `quiet` is a try without you. The screen belongs to what runs on the server then, so nothing is written on it.
static int connection(int quiet, const char *folder) {
  static FarIn in; static uint8_t b[65536]; char command[2400], hex[2048] = ""; struct winsize w; if (ioctl(0, TIOCGWINSZ, &w) || !w.ws_col) { w.ws_col = 80; w.ws_row = 24; } if (folder) for (size_t i = 0; folder[i] && i < 1000; i++) snprintf(hex + i * 2, 3, "%02x", (uint8_t)folder[i]);
  snprintf(command, sizeof command, "test -x ~/" FAR_FILE " || exit 127; exec ~/" FAR_FILE " join %s %llu %d %d %s", room, (unsigned long long)seen, w.ws_col, w.ws_row, hex); if (!start(command, quiet, -1)) return BROKEN;
  int hello = 0, old = 0; size_t match = 0; uint64_t until = 0; double heard = now(), asked = 0, begun = heard; in.n = 0; int result = BROKEN;
  for (;;) {
    double t = now(), next = hello ? (asked ? asked + 10 : heard + 20) : quiet ? begun + 25 : t + 3600; int ms = next > t ? (int)((next - t) * 1000) + 1 : 1;
    // Before the server answers, the keyboard belongs to ssh, which may ask for a password.
    struct pollfd p[3] = {{pipeIn, POLLIN, 0}, {hello || quiet ? 0 : -1, POLLIN, 0}, {bell[0], POLLIN, 0}}; int got = poll(p, 3, ms); if (got < 0) { if (errno == EINTR) continue; break; } t = now();
    if (p[2].revents) { char s; if (read(bell[0], &s, 1) == 1) { if (s == SIGWINCH) { if (hello && !ioctl(0, TIOCGWINSZ, &w)) { uint8_t r[4]; far_put(r, w.ws_col, 2); far_put(r + 2, w.ws_row, 2); far_send(pipeIn, 'r', r, 4); } }
        else if (s == SIGUSR1) { if (hello) { far_send(pipeIn, 'q', NULL, 0); struct pollfd q = {pipeIn, POLLIN, 0}; double end = now() + 1.5; while (now() < end && poll(&q, 1, 200) >= 0) if (q.revents && read(pipeIn, b, sizeof b) <= 0) break; result = LEAVE; } else result = CLOSE; break; }
        else if (s == SIGINT) { result = REFUSED; if (!quiet) break; } else { result = LEAVE; break; } } }
    if (p[1].revents) { ssize_t k = read(0, b, sizeof b); if (k <= 0 && errno != EINTR) { result = LEAVE; break; } if (k > 0 && hello) { if (!far_send(pipeIn, 'i', b, (uint32_t)k)) break; if (!asked) { far_send(pipeIn, 'p', NULL, 0); asked = t; } } }
    if (p[0].revents) {
      ssize_t k = hello ? read(pipeIn, in.b + in.n, sizeof in.b - in.n) : read(pipeIn, b, 1); if (k <= 0) { if (k < 0 && errno == EINTR) continue; break; } heard = t; asked = 0;
      if (!hello) { const char *h = FAR_HELLO; if ((char)b[0] == h[match]) match++; else match = (char)b[0] == h[0]; if (h[match]) continue; hello = 1; raw(1); in.n = 0; continue; }
      in.n += (size_t)k; size_t at = 0; char kind; uint8_t *d; uint32_t n; int r;
      while ((r = far_next(&in, &at, &kind, &d, &n)) > 0) {
        if (kind == 'h' && n == 17) { uint64_t from = far_get(d, 8); until = far_get(d + 8, 8); if (d[16] && seen) { out("\033c\033[2mThe terminal on the server had ended, maybe because the server was restarted. This is a new one.\033[0m\r\n"); } else if (!seen) out("\033c"); seen = from; if (until > seen) { old = 1; tell("old", "1"); } tell("state", "on"); }
        else if (kind == 's' && n == 8) { out("\033c"); seen = far_get(d, 8); if (!old && until > seen) { old = 1; tell("old", "1"); } }
        else if (kind == 'm') far_all(1, d, n);
        else if (kind == 'o') { if (old && seen + n >= until) { size_t a = (size_t)(until - seen); far_all(1, d, a); tell("old", "0"); old = 0; far_all(1, d + a, n - a); } else far_all(1, d, n); seen += n; }
        else if (kind == 'f') tellMore(d, n);
        else if (kind == 'x' && n == 1) { code = d[0]; result = ENDED; } }
      far_done(&in, at); if (r < 0 || result == ENDED) break;
    }
    if (hello && asked && t - asked >= 10) break; // no answer
    if (hello && !asked && t - heard >= 20) { if (!far_send(pipeIn, 'p', NULL, 0)) break; asked = t; }
    if (!hello && quiet && t - begun > 25) break;
  }
  if (old) tell("old", "0"); int silent = hello && result == BROKEN; int c = finish(1); if (silent) hangup(); if (hello || result != BROKEN) return result; return c == 126 || c == 127 ? ABSENT : REFUSED;
}

int nk_link(int n, char **a) {
  server = a[2]; room = a[3]; key = getenv("NOKTO_LINK_KEY"); if (!fineServer(server)) { out("This is not the name of a server.\r\n"); return 2; } for (const char *s = room; *s; s++) if (!strchr("0123456789abcdefABCDEF-", *s) && !((*s >= 'g' && *s <= 'z') || (*s >= 'G' && *s <= 'Z'))) return 2;
  const char *folder = n > 4 && *a[4] ? a[4] : NULL; if (tcgetattr(0, &cooked)) return 2;
  // name:22 is a port, the way ssh writes it in an address.
  const char *c = strrchr(server, ':'); int port = c && c[1] && strspn(c + 1, "0123456789") == strlen(c + 1) && (strchr(server, ':') == c || strchr(server, ']')); snprintf(target, sizeof target, port ? "ssh://%s" : "%s", server);
  snprintf(place, sizeof place, "/tmp/nokto-ssh-%d", getuid()); mkdir(place, 0700); struct stat st; if (lstat(place, &st) || !S_ISDIR(st.st_mode) || st.st_uid != getuid() || st.st_mode & 077) { out("Another user made a folder that Nokto needs in /tmp.\r\n"); return 2; } snprintf(control, sizeof control, "ControlPath=%s/%%C", place);
  if (pipe(bell)) return 1; for (int i = 0; i < 2; i++) { fcntl(bell[i], F_SETFD, FD_CLOEXEC); fcntl(bell[i], F_SETFL, O_NONBLOCK); } struct sigaction s = {0}; s.sa_handler = rang; s.sa_flags = SA_RESTART; int l[] = {SIGWINCH, SIGUSR1, SIGTERM, SIGHUP, SIGINT}; for (int i = 0; i < 5; i++) sigaction(l[i], &s, NULL); signal(SIGPIPE, SIG_IGN); signal(SIGTSTP, SIG_IGN); signal(SIGQUIT, SIG_IGN);
  char b[600]; int tries = 0, was = 0; snprintf(b, sizeof b, "\033[2mConnecting to %s\033[0m\r\n", server); out(b); tell("state", "connecting");
  for (;;) {
    int quiet = tries > 0; uint64_t from = seen; int r = connection(quiet, folder); if (seen != from || r == BROKEN) was = 1;
    if (r == ENDED) { raw(0); tell("state", "ended"); return code; } if (r == LEAVE) { raw(0); return 0; }
    if (r == CLOSE) { raw(0); if (!was) return 0; char e[200]; snprintf(e, sizeof e, "exec ~/" FAR_FILE " end %s", room); if (start(e, 1, -1)) { double end = now() + 15; int st_; while (now() < end && waitpid(ssh, &st_, WNOHANG) == 0) usleep(100000); } return 0; }
    if (r == ABSENT) { if (quiet) out("\033c"); int k = install(); if (k == 0) plain(); if (k > 0) { seen = 0; tries = 0; continue; } raw(0); tell("state", "ended"); return 1; }
    char why[300] = ""; if (quiet) said(why, sizeof why); int sign = quiet && r == REFUSED && (strstr(why, "ermission denied") || strstr(why, "erification failed") || strstr(why, "authenticat"));
    if (!was && !quiet) { raw(1); out("\r\n\033[2mNot connected. Press Return to try again.\033[0m\r\n"); tell("state", "refused"); int k; do k = wait_(); while (k > 0 && k != 13 && k != 3 && k != 4); if (k != 13) { raw(0); return 255; } raw(0); continue; }
    // It was there and is gone. It tries again by itself, first soon and then more slowly, or right away when you press Return.
    if (r == BROKEN) tries = 0; tries++; int wait = sign ? 86400 : tries < 2 ? 1 : tries < 6 ? 1 << (tries - 1) : 30; snprintf(b, sizeof b, "%s;%s", sign ? "signin" : "lost", why); tell("state", b); double at = now() + wait; int ask = 0;
    while (now() < at && !ask) { struct pollfd p[2] = {{0, POLLIN, 0}, {bell[0], POLLIN, 0}}; int ms = (int)((at - now()) * 1000) + 1; if (poll(p, 2, ms > 5000 ? 5000 : ms) < 0) continue; char q; if (p[1].revents && read(bell[0], &q, 1) == 1 && q != SIGWINCH && q != SIGINT) { if (q == SIGUSR1) { char e[200]; snprintf(e, sizeof e, "exec ~/" FAR_FILE " end %s", room); if (start(e, 1, -1)) { double end = now() + 15; int st_; while (now() < end && waitpid(ssh, &st_, WNOHANG) == 0) usleep(100000); } } raw(0); return 0; }
      if (p[0].revents) { uint8_t t[512]; ssize_t k = read(0, t, sizeof t); if (k <= 0) { raw(0); return 0; } if (memchr(t, 13, (size_t)k)) ask = 1; } }
    if (ask && sign) { out("\033c"); raw(0); seen = 0; tries = 0; } else tell("state", "connecting");
  }
}
#endif
