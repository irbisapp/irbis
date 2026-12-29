#pragma once
#include <errno.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>
/// How the Mac and the helper on a server talk, through the pipe that ssh makes. The number is in the name of the file on the server, so an old helper goes on with its terminals when a newer one is added.
#define FAR_VERSION "1"
#define FAR_HELLO "nokto-keep " FAR_VERSION "\n" // a server may print other things first
#define FAR_FILE ".nokto/keep-" FAR_VERSION
enum { FAR_MOST = 1 << 16, FAR_HEAD = 5 };
/// One letter, the length, and what belongs to it.
/// To the server: J from(8) cols(2) rows(2), i typed, r cols(2) rows(2), p are you there, q end the terminal.
/// To the Mac: h from(8) total(8) new(1), o printed, s from(8) after a gap, m the modes at that place, f what runs, p yes, x how it ended(1).
static inline void far_put(uint8_t *p, uint64_t v, int n) { for (int i = n - 1; i >= 0; i--) { p[i] = (uint8_t)v; v >>= 8; } }
static inline uint64_t far_get(const uint8_t *p, int n) { uint64_t v = 0; for (int i = 0; i < n; i++) v = v << 8 | p[i]; return v; }
static inline int far_all(int fd, const void *from, size_t n) { const uint8_t *p = from; while (n) { ssize_t k = write(fd, p, n); if (k > 0) { p += k; n -= (size_t)k; } else if (k == 0 || errno != EINTR) return 0; } return 1; }
static inline int far_send(int fd, char kind, const void *b, uint32_t n) { uint8_t h[FAR_HEAD + 64]; h[0] = (uint8_t)kind; far_put(h + 1, n, 4); if (n <= 64) { if (n) memcpy(h + FAR_HEAD, b, n); return far_all(fd, h, FAR_HEAD + n); } return far_all(fd, h, FAR_HEAD) && far_all(fd, b, n); }
/// Collects bytes until messages are whole.
typedef struct { uint8_t b[FAR_MOST * 2]; size_t n; } FarIn;
/// The next whole message, or 0. A length that makes no sense gives -1. Call far_next until it is 0, then far_done.
static inline int far_next(FarIn *in, size_t *at, char *kind, uint8_t **p, uint32_t *n) {
  if (in->n - *at < FAR_HEAD) return 0; uint32_t l = (uint32_t)far_get(in->b + *at + 1, 4); if (l > FAR_MOST) return -1; if (in->n - *at < FAR_HEAD + (size_t)l) return 0;
  *kind = (char)in->b[*at]; *p = in->b + *at + FAR_HEAD; *n = l; *at += FAR_HEAD + l; return 1;
}
static inline void far_done(FarIn *in, size_t at) { memmove(in->b, in->b + at, in->n - at); in->n -= at; }
