// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Linked into Lua by build.sh: what the C library for WebAssembly doesn't have.

#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/uio.h>
#include <unistd.h>

// There are no other programs, nor a place for temporary files.
int system(const char *command) {
  if (!command) return 0;
  errno = ENOTSUP;
  return -1;
}

FILE *tmpfile(void) {
  errno = ENOTSUP;
  return NULL;
}

// As in a terminal: lines are shown at once, and questions before they are
// answered. (wasm-ld's --wrap)
__attribute__((constructor)) static void by_line(void) {
  setvbuf(stdout, NULL, _IOLBF, 0);
}

ssize_t __real_readv(int fd, const struct iovec *list, int count);
ssize_t __wrap_readv(int fd, const struct iovec *list, int count) {
  if (fd == 0) fflush(stdout);
  return __real_readv(fd, list, count);
}

ssize_t __real_read(int fd, void *data, size_t size);
ssize_t __wrap_read(int fd, void *data, size_t size) {
  if (fd == 0) fflush(stdout);
  return __real_read(fd, data, size);
}

// Lua's errors jump out of functions with longjmp. clang 18 makes WebAssembly
// exceptions of that and calls these, which wasi-libc only has for newer ones.
typedef struct {
  uint32_t call, label;
} Jump;

static uint32_t last_call, temporary;

void setTempRet0(uint32_t value) { temporary = value; }
uint32_t getTempRet0(void) { return temporary; }

/// Remembers a setjmp of a function in its table, which has an empty last row.
Jump *saveSetjmp(uint32_t *call, uint32_t label, Jump *table, uint32_t size) {
  *call = ++last_call;
  for (uint32_t i = 0; i < size; i++) {
    if (table[i].call) continue;
    table[i] = (Jump){last_call, label};
    table[i + 1].call = 0;
    temporary = size;
    return table;
  }
  // Lua has one in a function, and the table has room for four.
  __builtin_trap();
}

/// Where to go on, or 0 if the jump is to another function.
uint32_t testSetjmp(uint32_t call, const Jump *table, uint32_t size) {
  for (uint32_t i = 0; i < size && table[i].call; i++) {
    if (table[i].call == call) return table[i].label;
  }
  return 0;
}
