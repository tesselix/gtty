// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

// Linux: the desktop's emoji picker, whichever is installed (see
// gtty_emoji.h).
#include "gtty_emoji.h"

#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

// Each copies the emoji picked. KDE's and GNOME's own first, then pickers
// the user installed, then IBus' (there with most desktops, the plainest).
static const char *const pickers[][3] = {
    { "plasma-emojier", NULL, NULL },
    { "gnome-characters", NULL, NULL },
    { "emote", NULL, NULL },
    { "smile", NULL, NULL },
    { "ibus", "emoji", NULL },
};
enum { n_pickers = sizeof pickers / sizeof pickers[0] };

// `name` is an executable in $PATH; its full path in `out`.
static bool findInPath(const char *name, char *out, size_t cap) {
    const char *p = getenv("PATH");
    if (p == NULL) return false;
    while (*p) {
        const char *e = strchr(p, ':');
        size_t n = e ? (size_t)(e - p) : strlen(p);
        if (n > 0 && snprintf(out, cap, "%.*s/%s", (int)n, p, name) < (int)cap && access(out, X_OK) == 0) return true;
        if (!e) break;
        p = e + 1;
    }
    return false;
}

static int find(char *path, size_t cap) {
    if (getenv("DISPLAY") == NULL && getenv("WAYLAND_DISPLAY") == NULL) return -1;
    for (int i = 0; i < n_pickers; i++)
        if (findInPath(pickers[i][0], path, cap)) return i;
    return -1;
}

bool gtty_emoji_supported(void) {
    char path[4096];
    return find(path, sizeof path) >= 0;
}

size_t gtty_emoji_take(char *out, size_t cap) {
    (void)out; (void)cap;
    return 0;
}

int gtty_emoji_open(void *window, float x, float y, float w, float h) {
    (void)window; (void)x; (void)y; (void)w; (void)h;
    char path[4096];
    int i = find(path, sizeof path);
    if (i < 0) return -1;
    const char *const argv[] = { path, pickers[i][1], NULL };
    // Detached (double fork): gtty never waits for the picker.
    pid_t child = fork();
    if (child < 0) return -1;
    if (child == 0) {
        pid_t pid;
        int rc = posix_spawn(&pid, path, NULL, NULL, (char *const *)argv, environ);
        _exit(rc == 0 ? 0 : 1);
    }
    int status = 0;
    while (waitpid(child, &status, 0) < 0) {}
    return WIFEXITED(status) && WEXITSTATUS(status) == 0 ? 0 : -1;
}
