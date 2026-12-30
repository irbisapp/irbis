#pragma once
#include <sys/types.h>
#include <termios.h>
#include <sys/ioctl.h>
#include "keep.h"
/// Starts a program on a new pseudo terminal that it controls. Returns the pid, or -1 with errno set. If the program cannot start, *failed is its errno.
pid_t irbis_spawn_pty(const char *path, char *const argv[], char *const envp[], const char *cwd, struct winsize *size, int *master, int *failed);

#include <stddef.h>
#include <stdint.h>
/// Pixels are premultiplied BGRA, 8 bits each, so text can lie on a see-through ground. Strides are in bytes.
void irbis_fill(uint8_t *dst, size_t stride, int w, int h, uint32_t bgra);
/// Puts a color through a glyph mask onto what is there.
void irbis_mask(uint8_t *dst, size_t stride, const uint8_t *mask, size_t mask_stride, int w, int h, uint32_t bgra);
/// Puts a premultiplied picture, such as an emoji, onto what is there.
void irbis_picture(uint8_t *dst, size_t stride, const uint8_t *src, size_t src_stride, int w, int h);

/// Starts a program in its own session with the given files as input, output and errors. Returns 0 or an errno.
int irbis_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd, int in, int out, int err, pid_t *pid);
