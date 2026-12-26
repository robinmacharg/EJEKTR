#include "cproc.h"

int cproc_pids_using_volume(const char *path, pid_t *buffer, int capacity) {
    int bytes = proc_listpidspath(PROC_ALL_PIDS, 0, path,
                                  PROC_LISTPIDSPATH_PATH_IS_VOLUME | PROC_LISTPIDSPATH_EXCLUDE_EVTONLY,
                                  buffer, capacity * (int)sizeof(pid_t));
    return bytes < 0 ? -1 : bytes / (int)sizeof(pid_t);
}
