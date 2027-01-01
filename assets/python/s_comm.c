// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Linked into Python and Lua by their build.sh, with wasm-ld's --wrap. What a program
// prints, reads and sleeps goes to s-comm instead of to WASI, so that s-comm
// can show it and stop it. s-comm also counts what it writes to files.

#include <errno.h>
#include <wasi/api.h>

#define IMPORT(name) \
  __attribute__((import_module("s_comm"), import_name(#name))) extern

IMPORT(write) void s_comm_write(int is_error, const void *data, size_t size);
/// Waits for at least one byte.
IMPORT(read) size_t s_comm_read(void *data, size_t size);
IMPORT(sleep) void s_comm_sleep(uint64_t nanoseconds);
/// Returns 0 if files would take too much space.
IMPORT(reserve) int s_comm_reserve(uint64_t size);

#define WRAP(name, ...)                            \
  __wasi_errno_t __real___wasi_##name(__VA_ARGS__); \
  __wasi_errno_t __wrap___wasi_##name(__VA_ARGS__)

static uint64_t total(const __wasi_ciovec_t *list, size_t count) {
  uint64_t size = 0;
  for (size_t i = 0; i < count; i++) size += list[i].buf_len;
  return size;
}

WRAP(fd_write, __wasi_fd_t fd, const __wasi_ciovec_t *list, size_t count,
     __wasi_size_t *written) {
  if (fd != 1 && fd != 2) {
    if (!s_comm_reserve(total(list, count))) return __WASI_ERRNO_NOSPC;
    return __real___wasi_fd_write(fd, list, count, written);
  }
  for (size_t i = 0; i < count; i++) {
    if (list[i].buf_len) s_comm_write(fd == 2, list[i].buf, list[i].buf_len);
  }
  *written = total(list, count);
  return 0;
}

WRAP(fd_pwrite, __wasi_fd_t fd, const __wasi_ciovec_t *list, size_t count,
     __wasi_filesize_t offset, __wasi_size_t *written) {
  if (!s_comm_reserve(total(list, count))) return __WASI_ERRNO_NOSPC;
  return __real___wasi_fd_pwrite(fd, list, count, offset, written);
}

WRAP(fd_filestat_set_size, __wasi_fd_t fd, __wasi_filesize_t size) {
  if (!s_comm_reserve(size)) return __WASI_ERRNO_NOSPC;
  return __real___wasi_fd_filestat_set_size(fd, size);
}

WRAP(fd_allocate, __wasi_fd_t fd, __wasi_filesize_t offset,
     __wasi_filesize_t size) {
  if (!s_comm_reserve(size)) return __WASI_ERRNO_NOSPC;
  return __real___wasi_fd_allocate(fd, offset, size);
}

WRAP(fd_read, __wasi_fd_t fd, const __wasi_iovec_t *list, size_t count,
     __wasi_size_t *read) {
  if (fd != 0) return __real___wasi_fd_read(fd, list, count, read);
  *read = 0;
  for (size_t i = 0; i < count; i++) {
    if (!list[i].buf_len) continue;
    *read = s_comm_read(list[i].buf, list[i].buf_len);
    break;
  }
  return 0;
}

WRAP(poll_oneoff, const __wasi_subscription_t *in, __wasi_event_t *out,
     size_t count, __wasi_size_t *events) {
  if (count != 1 || in->u.tag != __WASI_EVENTTYPE_CLOCK) {
    return __real___wasi_poll_oneoff(in, out, count, events);
  }
  const __wasi_subscription_clock_t *clock = &in->u.u.clock;
  uint64_t left = clock->timeout;
  if (clock->flags & __WASI_SUBCLOCKFLAGS_SUBSCRIPTION_CLOCK_ABSTIME) {
    __wasi_timestamp_t now;
    __wasi_errno_t error = __wasi_clock_time_get(clock->id, 1, &now);
    if (error) return error;
    left = left > now ? left - now : 0;
  }
  s_comm_sleep(left);
  *out = (__wasi_event_t){.userdata = in->userdata,
                          .type = __WASI_EVENTTYPE_CLOCK};
  *events = 1;
  return 0;
}
