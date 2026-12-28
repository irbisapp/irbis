#pragma once
#include <stdint.h>
#include <string.h>
/// How Nokto and its helper talk. The next version of Nokto has to understand the helper of this one, so a change here needs another magic.
#define NK_MAGIC 0x314b4b4eu
#define NK_ID 40
enum { NK_ADD = 'a', NK_NOTE = 'n', NK_DROP = 'd', NK_END = 'e', NK_TAKE = 't', NK_KEPT = 'k', NK_DONE = 'o', NK_THANKS = 'y' };
/// Every message starts with this. `len` bytes follow. A terminal comes along as a file.
typedef struct { uint32_t magic, len; uint8_t kind, pad[3]; char id[NK_ID]; } NkHead;
/// A terminal that was kept: this, then what Nokto noted about it, then what its programs printed since. `lost` means that the oldest of that is missing, `ended` that the shell is gone.
typedef struct { uint32_t noted, printed; uint8_t lost, ended, pad[2]; } NkKept;

#ifdef __APPLE__
#include <errno.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <unistd.h>
#define NK_MOST (64u << 20) // the largest message
static inline int nk_all_read(int fd, void *to, size_t n) { uint8_t *p = to; while (n) { ssize_t k = read(fd, p, n); if (k > 0) { p += k; n -= (size_t)k; } else if (k == 0 || errno != EINTR) return 0; } return 1; }
static inline int nk_all_write(int fd, const void *from, size_t n) { const uint8_t *p = from; while (n) { ssize_t k = write(fd, p, n); if (k > 0) { p += k; n -= (size_t)k; } else if (k == 0 || errno != EINTR) return 0; } return 1; }
/// The head of a message, and the terminal that may come with it.
static inline int nk_head_read(int fd, NkHead *h, int *with) {
  char room[CMSG_SPACE(sizeof(int))]; struct iovec v = {h, sizeof *h}; struct msghdr m = {0}; ssize_t k; *with = -1; m.msg_iov = &v; m.msg_iovlen = 1; m.msg_control = room; m.msg_controllen = sizeof room;
  do k = recvmsg(fd, &m, 0); while (k < 0 && errno == EINTR);
  if (k <= 0) return 0;
  for (struct cmsghdr *c = CMSG_FIRSTHDR(&m); c; c = CMSG_NXTHDR(&m, c)) if (c->cmsg_level == SOL_SOCKET && c->cmsg_type == SCM_RIGHTS && c->cmsg_len == CMSG_LEN(sizeof(int))) { memcpy(with, CMSG_DATA(c), sizeof(int)); fcntl(*with, F_SETFD, FD_CLOEXEC); }
  if ((size_t)k < sizeof *h && !nk_all_read(fd, (uint8_t *)h + k, sizeof *h - (size_t)k)) return 0;
  h->id[NK_ID - 1] = 0; return h->magic == NK_MAGIC && h->len <= NK_MOST;
}
static inline int nk_head_write(int fd, char kind, const char *id, uint32_t len, int with) {
  NkHead h = {NK_MAGIC, len, (uint8_t)kind, {0}, {0}}; if (id) strlcpy(h.id, id, NK_ID); char room[CMSG_SPACE(sizeof(int))] = {0}; struct iovec v = {&h, sizeof h}; struct msghdr m = {0}; ssize_t k; m.msg_iov = &v; m.msg_iovlen = 1;
  if (with >= 0) { m.msg_control = room; m.msg_controllen = sizeof room; struct cmsghdr *c = CMSG_FIRSTHDR(&m); c->cmsg_level = SOL_SOCKET; c->cmsg_type = SCM_RIGHTS; c->cmsg_len = CMSG_LEN(sizeof(int)); memcpy(CMSG_DATA(c), &with, sizeof(int)); }
  do k = sendmsg(fd, &m, 0); while (k < 0 && errno == EINTR);
  return k > 0 && ((size_t)k == sizeof h || nk_all_write(fd, (uint8_t *)&h + k, sizeof h - (size_t)k));
}
#endif
