#define _DEFAULT_SOURCE
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "after") == 0) {
        puts("heapaltstack_exec=ok");
        return 0;
    }

    void *stack = sbrk(0);
    if (stack == (void *)-1 ||
        sbrk(128 * 1024) == (void *)-1) {
        perror("sbrk");
        return 1;
    }
    stack_t ss = {0};
    ss.ss_sp = stack;
    ss.ss_size = 128 * 1024;
    if (sigaltstack(&ss, NULL) != 0) {
        perror("sigaltstack");
        return 1;
    }

    char *args[] = {"/bin/heapaltstack", "after", NULL};
    execv(args[0], args);
    perror("execv");
    return 1;
}
