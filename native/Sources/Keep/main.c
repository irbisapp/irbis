#include <stdio.h>
#include <string.h>
int nk_hold(const char *path, const char *data);
int nk_link(int n, char **a);
int nk_join(int n, char **a);
int nk_end(const char *id);
int nk_list(void);

int main(int n, char **a) {
#ifdef __APPLE__
  if (n == 4 && !strcmp(a[1], "hold")) return nk_hold(a[2], a[3]);
  if (n >= 4 && !strcmp(a[1], "link")) return nk_link(n, a);
#endif
  if (n >= 6 && !strcmp(a[1], "join")) return nk_join(n, a);
  if (n == 3 && !strcmp(a[1], "end")) return nk_end(a[2]);
  if (n == 2 && !strcmp(a[1], "list")) return nk_list();
  fputs("This is a part of Nokto. It keeps your terminals running. https://noktoterm.xyz\n\n  list      the terminals that run here\n  end ID    ends one of them\n", stderr); return 2;
}
