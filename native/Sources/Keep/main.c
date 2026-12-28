int nk_hold(const char *path, const char *data);
#include <stdio.h>
#include <string.h>

int main(int n, char **a) {
  if (n == 4 && !strcmp(a[1], "hold")) return nk_hold(a[2], a[3]);
  fputs("This is a part of Nokto. It keeps your terminals running. https://noktoterm.xyz\n", stderr); return 2;
}
