/* measure: run a command N times, print the best wall time (seconds) and
 * the peak resident set (KiB, the largest over the runs: getrusage of the
 * children).  Standard output of
 * the command goes to /dev/null.
 *
 *   measure N command [args...]
 */
#define _POSIX_C_SOURCE 200112L
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <sys/time.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <fcntl.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    int n, i;
    double best = -1;
    long rss = 0;
    if (argc < 3)
        return 2;
    n = atoi(argv[1]);
    for (i = 0; i < n; i++) {
        struct timeval t0, t1;
        struct rusage ru;
        int st;
        pid_t p;
        double t;
        gettimeofday(&t0, 0);
        p = fork();
        if (p == 0) {
            int fd = open("/dev/null", O_WRONLY);
            dup2(fd, 1);
            execvp(argv[2], argv + 2);
            _exit(127);
        }
        if (waitpid(p, &st, 0) < 0)
            return 1;
        getrusage(RUSAGE_CHILDREN, &ru);
        gettimeofday(&t1, 0);
        if (!WIFEXITED(st) || WEXITSTATUS(st) != 0) {
            fprintf(stderr, "measure: %s failed\n", argv[2]);
            return 1;
        }
        t = (t1.tv_sec - t0.tv_sec) + (t1.tv_usec - t0.tv_usec) / 1e6;
        if (best < 0 || t < best)
            best = t;
        if (ru.ru_maxrss > rss)
            rss = ru.ru_maxrss;
    }
    printf("%.3f %ld\n", best, rss);
    return 0;
}
