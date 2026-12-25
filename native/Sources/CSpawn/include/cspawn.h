#pragma once
#include <sys/types.h>
#include <termios.h>
#include <sys/ioctl.h>
/// Starts a program on a new pseudo terminal that it controls. Returns the pid, or -1 with errno set. If the program cannot start, *failed is its errno.
pid_t cue_spawn_pty(const char *path, char *const argv[], char *const envp[], const char *cwd, struct winsize *size, int *master, int *failed);
