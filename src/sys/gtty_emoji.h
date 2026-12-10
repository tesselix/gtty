// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

// The system's emoji picker.
//   macOS: the Character Viewer (NSApp orderFrontCharacterPalette), next
//   to the text cursor; the pick comes back through gtty_emoji_take.
//   Linux: no picker an app can ask for and get the text from, so an
//   installed one is started (KDE's plasma-emojier, GNOME's Characters,
//   IBus' `ibus emoji`, …): it copies the emoji, the user pastes it.
#pragma once
#include <stdbool.h>
#include <stddef.h>

// There is a picker to open.
bool gtty_emoji_supported(void);

// Open it. `window`: gtty's SDL_Window; x, y, w, h: the text cursor in it
// (window points, from the top left). 0: opened (Linux: started).
int gtty_emoji_open(void *window, float x, float y, float w, float h);

// The text picked since the last call (UTF-8) in `out`; its length, 0:
// none. Always 0 on Linux.
size_t gtty_emoji_take(char *out, size_t cap);
