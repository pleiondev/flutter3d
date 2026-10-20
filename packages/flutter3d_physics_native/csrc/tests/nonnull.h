/*
 * glibc's contract for the C library's memory functions, on every libc the
 * C tests are built against: test/c_unit_test.dart includes this ahead of
 * each file, the core's among them. glibc declares memcpy's and memset's
 * pointers nonnull even for nought bytes, so the undefined-behaviour
 * sanitiser on Linux reports a null one; Apple's libc declares nothing, and
 * a Mac would build the same call clean. Redeclared here, a Mac reports it
 * too.
 */
#ifndef F3D_NONNULL_H_
#define F3D_NONNULL_H_

#include <stddef.h>

void *memcpy(void *to, const void *from, size_t bytes) __attribute__((nonnull(1, 2)));
void *memset(void *block, int value, size_t bytes) __attribute__((nonnull(1)));

#endif
