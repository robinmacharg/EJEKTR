#ifndef CPROC_H
#define CPROC_H
#include <libproc.h>
#include <sys/proc_info.h>

/// PIDs with something open on the volume containing `path`, ignoring event-only
/// watchers, which don't stop an unmount. Returns the count, or -1.
int cproc_pids_using_volume(const char *path, pid_t *buffer, int capacity);
#endif
