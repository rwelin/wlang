/* pmu_count: the user-mode instructions a program retires, through
 * perf_event_open (works with perf_event_paranoid = 2; no perf or
 * valgrind needed). The program's stdout goes to /dev/null.
 *
 *   cc -O2 -o build/tmp/pmu_count tools/pmu_count.c
 *   setarch -R build/tmp/pmu_count PROGRAM ARGS...
 *
 * Counts vary slightly with address-space randomisation: run under
 * `setarch -R` and compare runs of the same binary. Used to measure the
 * success-path cost of the error trace (docs/design.md decision 91).
 */
#define _GNU_SOURCE
#include <linux/perf_event.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <fcntl.h>
int main(int argc, char **argv) {
    int p[2]; pipe(p);
    pid_t c = fork();
    if (c == 0) {
        char b; close(p[1]); read(p[0], &b, 1);
        int fd = open("/dev/null", O_WRONLY); dup2(fd, 1);
        execv(argv[1], argv + 1); _exit(127);
    }
    struct perf_event_attr a; memset(&a, 0, sizeof a);
    a.size = sizeof a; a.type = PERF_TYPE_HARDWARE; a.config = PERF_COUNT_HW_INSTRUCTIONS;
    a.disabled = 1; a.enable_on_exec = 1; a.exclude_kernel = 1; a.exclude_hv = 1; a.inherit = 1;
    int fd = syscall(SYS_perf_event_open, &a, c, -1, -1, 0);
    if (fd < 0) { perror("perf_event_open"); return 1; }
    close(p[0]); write(p[1], "x", 1); close(p[1]);
    int st; waitpid(c, &st, 0);
    uint64_t n = 0; read(fd, &n, sizeof n);
    printf("%llu\n", (unsigned long long)n);
    return 0;
}
