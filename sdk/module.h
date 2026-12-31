#pragma once
// MX01 ABI. A module borrows the worker stack and returns an exit code.
typedef struct {
    unsigned version;
    void (*puts_line)(const char *);
    void (*led)(unsigned, int);
    void (*sleep_ms)(unsigned);
    int (*stopping)(void);
} McApi;
int app_main(const McApi *api);
