// nokto-keep hold SOCKET FOLDER: a second hand on every terminal of Irbis.
// While Irbis is open this only waits. When Irbis goes away, for whatever reason, it reads what the programs print, so none of them stops, and hands every terminal to the next Irbis.
// Nothing is written to disk. Only programs of the same user can ask.
#ifdef __APPLE__
#include "keep.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

enum { ROOM = 4 << 20, SEATS = 512 }; // output kept per terminal, terminals

typedef struct { char id[NK_ID]; int fd; uint8_t *note; uint32_t noted; uint8_t *out; size_t start, len; uint8_t lost, ended; } Seat;
static Seat seats[SEATS]; static int count = 0;

static Seat *seat(const char *id) { for (int i = 0; i < count; i++) if (!strcmp(seats[i].id, id)) return &seats[i]; return NULL; }
static void drop(Seat *s) { if (s->fd >= 0) close(s->fd); free(s->note); free(s->out); *s = seats[--count]; memset(&seats[count], 0, sizeof *s); }

/// Adds output, and lets the oldest go when there is no more room. It goes on at the start of a line, so that no half sequence is left at the front.
static void keep(Seat *s, const uint8_t *b, size_t n) {
  if (!s->out && !(s->out = malloc(ROOM * 2))) { s->lost = 1; return; }
  if (s->len + n > ROOM) { size_t cut = s->len + n - ROOM + ROOM / 4; s->lost = 1; if (cut >= s->len) s->start = s->len = 0; else { uint8_t *p = s->out + s->start + cut, *nl = memchr(p, '\n', s->len - cut); size_t skip = nl ? (size_t)(nl + 1 - (s->out + s->start)) : cut; s->start += skip; s->len -= skip; } }
  if (s->start + s->len + n > ROOM * 2) { memmove(s->out, s->out + s->start, s->len); s->start = 0; }
  memcpy(s->out + s->start + s->len, b, n); s->len += n;
}
static void drain(Seat *s) {
  static uint8_t b[65536];
  for (int i = 0; i < 8; i++) { ssize_t n = read(s->fd, b, sizeof b); if (n > 0) { keep(s, b, (size_t)n); if (n < 1024) return; } else { if (n == 0 || (errno != EAGAIN && errno != EINTR)) { s->ended = 1; close(s->fd); s->fd = -1; } return; } }
}

/// One message from Irbis. False when the talk is over.
static int hear(int fd) {
  NkHead h; int with; uint8_t *b = NULL; if (!nk_head_read(fd, &h, &with)) { if (with >= 0) close(with); return 0; }
  if (h.len && (!(b = malloc(h.len)) || !nk_all_read(fd, b, h.len))) { free(b); if (with >= 0) close(with); return 0; }
  Seat *s = seat(h.id);
  switch (h.kind) {
  case NK_ADD: if (with < 0) break; if (!s && count < SEATS) { s = &seats[count++]; strlcpy(s->id, h.id, NK_ID); s->fd = -1; } if (s) { if (s->fd >= 0) close(s->fd); s->fd = with; with = -1; free(s->note); s->note = b; s->noted = h.len; b = NULL; } break;
  case NK_NOTE: if (s) { free(s->note); s->note = b; s->noted = h.len; b = NULL; } break;
  case NK_DROP: if (s) drop(s); break;
  case NK_END: exit(0); // closes every terminal, as if their windows were closed
  default: break; }
  free(b); if (with >= 0) close(with); return 1;
}
/// Hands everything over. Only when the other side says that it has it all does this program end, which leaves the terminals to it.
static void give(int fd) {
  for (int i = 0; i < count; i++) { Seat *s = &seats[i]; NkKept k = {s->noted, (uint32_t)s->len, s->lost, s->ended, {0}};
    if (!nk_head_write(fd, NK_KEPT, s->id, (uint32_t)sizeof k + s->noted + (uint32_t)s->len, s->fd) || !nk_all_write(fd, &k, sizeof k) || !nk_all_write(fd, s->note, s->noted) || !nk_all_write(fd, s->out ? s->out + s->start : NULL, s->len)) return; }
  NkHead h; int with; if (!nk_head_write(fd, NK_DONE, NULL, 0, -1)) return;
  if (nk_head_read(fd, &h, &with) && h.kind == NK_THANKS) exit(0);
  if (with >= 0) close(with);
}
static void visitor(int door) {
  int c = accept(door, NULL, NULL); if (c < 0) return; uid_t u; gid_t g; int on = 1; struct timeval t = {10, 0}; NkHead h; int with = -1;
  fcntl(c, F_SETFD, FD_CLOEXEC); fcntl(c, F_SETFL, 0); setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on); setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &t, sizeof t); setsockopt(c, SOL_SOCKET, SO_SNDTIMEO, &t, sizeof t);
  if (!getpeereid(c, &u, &g) && u == getuid() && nk_head_read(c, &h, &with)) { if (with >= 0) close(with); if (h.kind == NK_TAKE) give(c); else if (h.kind == NK_END) exit(0); }
  close(c);
}

static char door_path[sizeof ((struct sockaddr_un *)0)->sun_path];
static void leave(void) { if (door_path[0]) unlink(door_path); }

int nk_hold(const char *path, const char *data) {
  struct sockaddr_un a = {0}; a.sun_family = AF_UNIX; if (strlen(path) >= sizeof a.sun_path) return 2; strlcpy(a.sun_path, path, sizeof a.sun_path);
  signal(SIGPIPE, SIG_IGN); signal(SIGHUP, SIG_IGN); signal(SIGINT, SIG_IGN); umask(077);
  char wait[sizeof a.sun_path]; if (snprintf(wait, sizeof wait, "%s.wait", path) >= (int)sizeof wait) return 2; strlcpy(a.sun_path, wait, sizeof a.sun_path);
  int door = socket(AF_UNIX, SOCK_STREAM, 0), talk = 0; if (door < 0) return 1; fcntl(door, F_SETFD, FD_CLOEXEC); unlink(wait); if (bind(door, (struct sockaddr *)&a, sizeof a) || listen(door, 4)) return 1;
  strlcpy(door_path, wait, sizeof door_path); atexit(leave); if (write(1, "ok\n", 3) != 3) return 1; if (chdir("/")) return 1;
  // Irbis is open. It says which terminals there are, and its end is the end of this loop.
  while (hear(talk)) {}
  close(talk); if (!count) return 0;
  // Only now the door gets its real name, so whoever finds it knows that these terminals wait for someone.
  if (rename(wait, path)) return 1; strlcpy(door_path, path, sizeof door_path);
  static struct pollfd p[SEATS + 1]; static int who[SEATS + 1]; fcntl(door, F_SETFL, O_NONBLOCK);
  for (int i = 0; i < count; i++) if (seats[i].fd >= 0) fcntl(seats[i].fd, F_SETFL, O_NONBLOCK);
  for (;;) {
    int n = 0, live = 0; p[n].fd = door; p[n++].events = POLLIN;
    for (int i = 0; i < count; i++) if (seats[i].fd >= 0) { live++; who[n] = i; p[n].fd = seats[i].fd; p[n++].events = POLLIN; }
    if (!live) return 0; // every shell has ended by itself, so there is nothing to come back to
    int got = poll(p, (nfds_t)n, 30000); if (got < 0) { if (errno == EINTR) continue; return 1; }
    // Without Irbis's folder nobody will come back. The door gets a new date, so that macOS does not tidy it away.
    if (!got) { struct stat st; if (lstat(data, &st) && errno == ENOENT) return 0; utimes(path, NULL); continue; }
    for (int i = 1; i < n; i++) if (p[i].revents) drain(&seats[who[i]]);
    if (p[0].revents) visitor(door);
  }
}
#endif
