// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

// Characters drawn as one (a family emoji, a flag, a letter with its vowel
// signs): which picture of a font they make together. SDL_ttf alone draws
// one character at a time.
//   macOS: CoreText draws the picture (gtty_cluster_draw).
//   Linux: HarfBuzz, if it is installed (libharfbuzz.so.0, dlopen), tells
//   which glyphs to draw (gtty_shape); SDL_ttf draws them. Also built on
//   macOS, for testing (GTTY_SHAPER=harfbuzz).
#pragma once
#include <stdbool.h>
#include <stdint.h>

// One glyph of a font, and where its visible part goes: from the start of
// the text to the right, and from the baseline up to its top (pixels).
typedef struct {
    uint32_t glyph;
    float x, y;
} gtty_glyph;

// HarfBuzz is there.
bool gtty_shape_supported(void);

// Shape `n` characters with the font file `font` (its first face) at `px`
// pixels: the glyphs in `out`, how far they go in `advance`. Their number;
// 0: no HarfBuzz, more than `cap`, or a character the font doesn't have.
int gtty_shape(const char *font, const uint32_t *cps, int n, float px, gtty_glyph *out, int cap, float *advance);

// macOS only: the characters drawn with CoreText, in the font file `font`
// at `px` pixels: 32-bit pixels 0xAARRGGBB, alpha multiplied in, text in
// white. `emoji`: one picture on a canvas with room around it; when the
// font has none for all of them, their first one's. Else a line of text,
// as high as the font's. free() it; NULL: failed.
uint32_t *gtty_cluster_draw(const char *font, const uint32_t *cps, int n, float px, bool emoji, int *w, int *h);
