// Copyright 2026 LIWENSG contributors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//
// Tiny POSIX-only native runtime stub for LIWENSG:
//   * direct argv-based process execution (no shell), with a hard timeout
//   * realpath / rename / recursive mkdir / unlink helpers
//   * clock access for deterministic temporary names
//
// The MoonBit side never concatenates shell command strings: every argument
// crosses this boundary as an explicit NUL-free string segment.

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "moonbit.h"

#define LIWENSG_RECORD_SEP 0x1e
#define LIWENSG_UNIT_SEP 0x1f
#define LIWENSG_MAX_ARGS 256
#define LIWENSG_HEADER_BYTES 12

MOONBIT_FFI_EXPORT int64_t liwensg_now_nanos(void) {
  struct timespec ts;
  if (clock_gettime(CLOCK_REALTIME, &ts) != 0) {
    return 0;
  }
  return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}

MOONBIT_FFI_EXPORT int32_t liwensg_fs_rename(moonbit_bytes_t from,
                                             moonbit_bytes_t to) {
  return (int32_t)rename((const char *)from, (const char *)to);
}

MOONBIT_FFI_EXPORT int32_t liwensg_fs_unlink(moonbit_bytes_t path) {
  return (int32_t)unlink((const char *)path);
}

MOONBIT_FFI_EXPORT int32_t liwensg_fs_mkdir_p(moonbit_bytes_t path) {
  const char *raw = (const char *)path;
  size_t len = strlen(raw);
  if (len == 0) {
    return -1;
  }
  char *copy = (char *)malloc(len + 1);
  if (copy == NULL) {
    return -1;
  }
  memcpy(copy, raw, len + 1);
  for (size_t i = 1; i < len; i++) {
    if (copy[i] == '/') {
      copy[i] = '\0';
      if (mkdir(copy, 0777) != 0 && errno != EEXIST) {
        free(copy);
        return -1;
      }
      copy[i] = '/';
    }
  }
  int32_t status = 0;
  if (mkdir(copy, 0777) != 0 && errno != EEXIST) {
    status = -1;
  }
  free(copy);
  return status;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t liwensg_fs_realpath(moonbit_bytes_t path) {
  char *resolved = realpath((const char *)path, NULL);
  if (resolved == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  size_t len = strlen(resolved);
  moonbit_bytes_t out = moonbit_make_bytes((int32_t)len, 0);
  memcpy(out, resolved, len);
  free(resolved);
  return out;
}

static uint8_t *liwensg_slurp(const char *path, size_t *out_len) {
  *out_len = 0;
  FILE *handle = fopen(path, "rb");
  if (handle == NULL) {
    return NULL;
  }
  if (fseek(handle, 0, SEEK_END) != 0) {
    fclose(handle);
    return NULL;
  }
  long size = ftell(handle);
  if (size < 0) {
    fclose(handle);
    return NULL;
  }
  rewind(handle);
  size_t capacity = (size_t)size;
  uint8_t *buffer = (uint8_t *)malloc(capacity == 0 ? 1 : capacity);
  if (buffer == NULL) {
    fclose(handle);
    return NULL;
  }
  size_t got = fread(buffer, 1, capacity, handle);
  fclose(handle);
  *out_len = got;
  return buffer;
}

static moonbit_bytes_t liwensg_make_result(int32_t code,
                                           const uint8_t *out_bytes,
                                           size_t out_len,
                                           const uint8_t *err_bytes,
                                           size_t err_len) {
  if (out_len > 0x7fffffffU) {
    out_len = 0x7fffffffU;
  }
  if (err_len > 0x7fffffffU) {
    err_len = 0x7fffffffU;
  }
  size_t total = LIWENSG_HEADER_BYTES + out_len + err_len;
  moonbit_bytes_t result = moonbit_make_bytes((int32_t)total, 0);
  uint32_t out32 = (uint32_t)out_len;
  uint32_t err32 = (uint32_t)err_len;
  memcpy(result, &code, 4);
  memcpy(result + 4, &out32, 4);
  memcpy(result + 8, &err32, 4);
  if (out_len != 0) {
    memcpy(result + LIWENSG_HEADER_BYTES, out_bytes, out_len);
  }
  if (err_len != 0) {
    memcpy(result + LIWENSG_HEADER_BYTES + out_len, err_bytes, err_len);
  }
  return result;
}

static void liwensg_child_fail(const char *prefix, const char *detail) {
  char message[512];
  int written = snprintf(message, sizeof(message), "%s: %s\n", prefix,
                         detail == NULL ? "unknown error" : detail);
  if (written > 0) {
    size_t len = (size_t)written;
    if (len >= sizeof(message)) {
      len = sizeof(message) - 1;
    }
    if (write(STDERR_FILENO, message, len) < 0) {
      /* best-effort diagnostic in child process */
    }
  }
}

// Spec layout (all segments NUL-free):
//   <cwd> 0x1e <timeout_ms> 0x1e <program> 0x1f <arg1> 0x1f <arg2> ...
// Result layout: int32 exit_code | uint32 stdout_len | uint32 stderr_len |
//                stdout bytes | stderr bytes
MOONBIT_FFI_EXPORT moonbit_bytes_t
liwensg_process_run(moonbit_bytes_t spec) {
  char *text = strdup((const char *)spec);
  if (text == NULL) {
    return liwensg_make_result(-1, NULL, 0, NULL, 0);
  }
  char *cursor = text;
  char *sep = strchr(cursor, LIWENSG_RECORD_SEP);
  if (sep == NULL) {
    free(text);
    return liwensg_make_result(-1, NULL, 0, NULL, 0);
  }
  *sep = '\0';
  const char *cwd = cursor;
  cursor = sep + 1;
  sep = strchr(cursor, LIWENSG_RECORD_SEP);
  if (sep == NULL) {
    free(text);
    return liwensg_make_result(-1, NULL, 0, NULL, 0);
  }
  *sep = '\0';
  int timeout_ms = atoi(cursor);
  char *command = sep + 1;

  char *argv[LIWENSG_MAX_ARGS];
  int argc = 0;
  char *save = NULL;
  char *token = strtok_r(command, "\x1f", &save);
  while (token != NULL && argc < LIWENSG_MAX_ARGS - 1) {
    argv[argc++] = token;
    token = strtok_r(NULL, "\x1f", &save);
  }
  argv[argc] = NULL;
  if (argc == 0) {
    free(text);
    return liwensg_make_result(-1, NULL, 0, NULL, 0);
  }

  char out_path[] = "/tmp/liwensg_stdout_XXXXXX";
  char err_path[] = "/tmp/liwensg_stderr_XXXXXX";
  int out_fd = mkstemp(out_path);
  int err_fd = mkstemp(err_path);
  if (out_fd < 0 || err_fd < 0) {
    if (out_fd >= 0) {
      close(out_fd);
      unlink(out_path);
    }
    if (err_fd >= 0) {
      close(err_fd);
      unlink(err_path);
    }
    free(text);
    return liwensg_make_result(-1, NULL, 0, NULL, 0);
  }

  pid_t pid = fork();
  if (pid < 0) {
    close(out_fd);
    close(err_fd);
    unlink(out_path);
    unlink(err_path);
    free(text);
    return liwensg_make_result(-1, NULL, 0, NULL, 0);
  }

  if (pid == 0) {
    if (cwd != NULL && cwd[0] != '\0' && chdir(cwd) != 0) {
      liwensg_child_fail("liwensg: chdir failed", strerror(errno));
      _exit(127);
    }
    int null_fd = open("/dev/null", O_RDONLY);
    if (null_fd >= 0) {
      (void)dup2(null_fd, STDIN_FILENO);
      if (null_fd > STDERR_FILENO) {
        close(null_fd);
      }
    }
    if (dup2(out_fd, STDOUT_FILENO) < 0 || dup2(err_fd, STDERR_FILENO) < 0) {
      liwensg_child_fail("liwensg: dup2 failed", strerror(errno));
      _exit(127);
    }
    if (out_fd > STDERR_FILENO) {
      close(out_fd);
    }
    if (err_fd > STDERR_FILENO) {
      close(err_fd);
    }
    execvp(argv[0], argv);
    liwensg_child_fail("liwensg: exec failed", strerror(errno));
    _exit(127);
  }

  close(out_fd);
  close(err_fd);

  int status = 0;
  int timed_out = 0;
  if (timeout_ms <= 0) {
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
    }
  } else {
    int elapsed_ms = 0;
    struct timespec nap;
    nap.tv_sec = 0;
    nap.tv_nsec = 2000000L;
    for (;;) {
      pid_t probe = waitpid(pid, &status, WNOHANG);
      if (probe == pid) {
        break;
      }
      if (probe < 0 && errno != EINTR) {
        break;
      }
      if (elapsed_ms >= timeout_ms) {
        kill(pid, SIGKILL);
        while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
        }
        timed_out = 1;
        break;
      }
      nanosleep(&nap, NULL);
      elapsed_ms += 2;
    }
  }

  int32_t code;
  if (timed_out) {
    code = -2;
  } else if (WIFEXITED(status)) {
    code = (int32_t)WEXITSTATUS(status);
  } else if (WIFSIGNALED(status)) {
    code = (int32_t)(128 + WTERMSIG(status));
  } else {
    code = -3;
  }

  size_t out_len = 0;
  size_t err_len = 0;
  uint8_t *out_bytes = liwensg_slurp(out_path, &out_len);
  uint8_t *err_bytes = liwensg_slurp(err_path, &err_len);
  moonbit_bytes_t result =
      liwensg_make_result(code, out_bytes, out_len, err_bytes, err_len);
  free(out_bytes);
  free(err_bytes);
  unlink(out_path);
  unlink(err_path);
  free(text);
  return result;
}
