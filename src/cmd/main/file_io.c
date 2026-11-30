#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "moonbit.h"

static char *path_string(moonbit_bytes_t bytes) {
  size_t length = (size_t)Moonbit_array_length(bytes);
  if (length == 0 || memchr(bytes, 0, length) != NULL) return NULL;
  char *path = malloc(length + 1);
  if (path != NULL) {
    memcpy(path, bytes, length);
    path[length] = '\0';
  }
  return path;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t kanon_read_file(moonbit_bytes_t input, int32_t *ok) {
  *ok = 0;
  char *path = path_string(input);
  if (path == NULL) return moonbit_make_bytes_raw(0);
  int fd = open(path, O_RDONLY | O_NONBLOCK);
  free(path);
  if (fd < 0) return moonbit_make_bytes_raw(0);

  struct stat info;
  if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode) ||
      info.st_size < 0 || info.st_size > INT32_MAX) {
    close(fd);
    return moonbit_make_bytes_raw(0);
  }
  int32_t size = (int32_t)info.st_size;
  moonbit_bytes_t data = moonbit_make_bytes_raw(size);
  size_t offset = 0;
  while (offset < (size_t)size) {
    ssize_t count = read(fd, data + offset, (size_t)size - offset);
    if (count < 0 && errno == EINTR) continue;
    if (count <= 0) break;
    offset += (size_t)count;
  }
  unsigned char extra;
  ssize_t tail;
  do {
    tail = read(fd, &extra, 1);
  } while (tail < 0 && errno == EINTR);
  if (close(fd) == 0 && offset == (size_t)size && tail == 0) {
    *ok = 1;
  }
  return data;
}

static int same_file(const struct stat *left, const struct stat *right) {
  return left->st_dev == right->st_dev && left->st_ino == right->st_ino;
}

/* 1: writable destination kind, 0: file/path error, -1: aliases input. */
static int check_destination(const char *out, const char *original, const char *schema) {
  struct stat input_info, schema_info, out_info;
  if (!out || !original || !schema ||
      stat(original, &input_info) != 0 || !S_ISREG(input_info.st_mode) ||
      stat(schema, &schema_info) != 0 || !S_ISREG(schema_info.st_mode)) return 0;
  if (stat(out, &out_info) != 0) return errno == ENOENT ? 1 : 0;
  if (same_file(&out_info, &input_info) || same_file(&out_info, &schema_info)) return -1;
  return S_ISREG(out_info.st_mode) ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t kanon_check_destination(moonbit_bytes_t out_bytes, moonbit_bytes_t original_bytes,
                                moonbit_bytes_t schema_bytes) {
  char *out = path_string(out_bytes);
  char *original = path_string(original_bytes);
  char *schema = path_string(schema_bytes);
  int status = check_destination(out, original, schema);
  free(out);
  free(original);
  free(schema);
  return status;
}

MOONBIT_FFI_EXPORT
int32_t kanon_console(moonbit_bytes_t data, int32_t to_stderr) {
#ifdef SIGPIPE
  if (signal(SIGPIPE, SIG_IGN) == SIG_ERR) return 0;
#endif
  FILE *stream = to_stderr ? stderr : stdout;
  size_t length = (size_t)Moonbit_array_length(data);
  return fwrite(data, 1, length, stream) == length && fflush(stream) == 0;
}

/* As in check_destination, plus -2 when the report could not be written. */
static int publish_csv(const char *out, const char *original, const char *schema,
                       moonbit_bytes_t data, moonbit_bytes_t report) {
  int status = check_destination(out, original, schema);
  if (status != 1) return status;

  /* Stage in the destination directory so rename is one filesystem operation. */
  const char *slash = strrchr(out, '/');
  size_t directory = slash == NULL ? 0 : (size_t)(slash - out) + 1;
  const char suffix[] = ".kanon-XXXXXX";
  char *temp = malloc(directory + sizeof(suffix));
  if (temp == NULL) return 0;
  memcpy(temp, out, directory);
  memcpy(temp + directory, suffix, sizeof(suffix));
  int fd = mkstemp(temp);
  if (fd < 0) {
    free(temp);
    return 0;
  }
  size_t length = (size_t)Moonbit_array_length(data);
  size_t offset = 0;
  while (offset < length) {
    ssize_t count = write(fd, data + offset, length - offset);
    if (count < 0 && errno == EINTR) continue;
    if (count <= 0) break;
    offset += (size_t)count;
  }
  int synced = offset == length && fsync(fd) == 0;
  status = close(fd) == 0 && synced ? 1 : 0;
  /* Report before replacing the destination so EPIPE leaves it untouched. */
  if (status == 1 && !kanon_console(report, 0)) status = -2;
  if (status == 1) status = check_destination(out, original, schema);
  if (status == 1 && rename(temp, out) != 0) status = 0;
  if (status != 1) unlink(temp);
  free(temp);
  return status;
}

MOONBIT_FFI_EXPORT
int32_t kanon_publish(moonbit_bytes_t out_bytes, moonbit_bytes_t original_bytes,
                      moonbit_bytes_t schema_bytes, moonbit_bytes_t data,
                      moonbit_bytes_t report) {
  char *out = path_string(out_bytes);
  char *original = path_string(original_bytes);
  char *schema = path_string(schema_bytes);
  int status = publish_csv(out, original, schema, data, report);
  free(out);
  free(original);
  free(schema);
  return status;
}

MOONBIT_FFI_EXPORT
void kanon_exit(int32_t code) {
  exit(code);
}
