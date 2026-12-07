/* The runtime's exit path (src/probe.c) for the tests that link runtime*.c without the loader. */
#include <stdio.h>
#include <unistd.h>
__attribute__((noreturn)) void runtime_quit(int code) { fflush(NULL); _exit(code); }
