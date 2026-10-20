/*
 * The core's memory, tested in C: nought bytes copied from or zeroed at a
 * null pointer is nothing at all, which the C library's memcpy and memset
 * do not promise — under the sanitiser, with glibc's nonnull contract
 * (nonnull.h), a call that reached them would fail this run.
 */
#include <string.h>

#include "check.h"

static void test_nought_bytes_from_nowhere(void) {
  f3d_real to[2] = {F3D_R(1.0), F3D_R(2.0)};
  f3d_copy(to, NULL, 0);
  f3d_copy(NULL, NULL, 0);
  f3d_copy(NULL, to, 0);
  CHECK(to[0] == F3D_R(1.0) && to[1] == F3D_R(2.0));
}

static void test_nought_bytes_at_nowhere(void) {
  f3d_zero(NULL, 0);
  CHECK(1);
}

static void test_bytes_still_move(void) {
  const f3d_real from[2] = {F3D_R(3.0), F3D_R(4.0)};
  f3d_real to[2] = {F3D_R(0.0), F3D_R(0.0)};
  f3d_copy(to, from, sizeof to);
  CHECK(memcmp(to, from, sizeof to) == 0);
  f3d_zero(to, sizeof to);
  CHECK(to[0] == F3D_R(0.0) && to[1] == F3D_R(0.0));
}

int main(void) {
  test_nought_bytes_from_nowhere();
  test_nought_bytes_at_nowhere();
  test_bytes_still_move();
  return finish();
}
