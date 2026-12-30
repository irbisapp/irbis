#include "cirbis.h"
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <unistd.h>
#include <util.h>

pid_t irbis_spawn_pty(const char *path, char *const argv[], char *const envp[], const char *cwd, struct winsize *size, int *master, int *failed) {
  int tell[2]; *failed = 0;
  if (pipe(tell)) return -1;
  fcntl(tell[0], F_SETFD, FD_CLOEXEC); fcntl(tell[1], F_SETFD, FD_CLOEXEC);
  pid_t pid = forkpty(master, NULL, NULL, size); // makes the terminal the controlling one, which posix_spawn cannot
  if (pid == 0) { // only calls that are safe after fork
    sigset_t none; sigemptyset(&none); sigprocmask(SIG_SETMASK, &none, NULL);
    for (int s = 1; s < NSIG; s++) signal(s, SIG_DFL);
    for (int f = 3, n = getdtablesize(); f < n && f < 4096; f++) if (f != tell[1]) close(f);
    if (chdir(cwd)) chdir("/");
    execve(path, argv, envp);
    int e = errno; write(tell[1], &e, sizeof e); _exit(127);
  }
  close(tell[1]);
  if (pid > 0) { ssize_t n; do n = read(tell[0], failed, sizeof *failed); while (n < 0 && errno == EINTR); if (n <= 0) *failed = 0; fcntl(*master, F_SETFD, FD_CLOEXEC); }
  close(tell[0]); return pid;
}

#include <spawn.h>
int irbis_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd, int in, int out, int err, pid_t *pid) {
  posix_spawn_file_actions_t f; posix_spawnattr_t a; sigset_t none, all; sigemptyset(&none); sigfillset(&all);
  posix_spawn_file_actions_init(&f); posix_spawnattr_init(&a);
  posix_spawnattr_setflags(&a, POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF);
  posix_spawnattr_setsigmask(&a, &none); posix_spawnattr_setsigdefault(&a, &all);
  posix_spawn_file_actions_adddup2(&f, in, 0); posix_spawn_file_actions_adddup2(&f, out, 1); posix_spawn_file_actions_adddup2(&f, err, 2);
  posix_spawn_file_actions_addchdir_np(&f, cwd);
  int r = posix_spawn(pid, path, &f, &a, argv, envp);
  posix_spawn_file_actions_destroy(&f); posix_spawnattr_destroy(&a); return r;
}
