// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

// HarfBuzz through dlopen, its few types declared here: gtty has no build
// dependency on it. See gtty_shape.h.

#include "gtty_shape.h"

#include <dlfcn.h>
#include <stddef.h>
#include <string.h>

typedef struct {
    uint32_t codepoint, mask, cluster, var1, var2;
} glyph_info;

typedef struct {
    int32_t x_advance, y_advance, x_offset, y_offset;
    uint32_t var;
} glyph_position;

typedef struct {
    int32_t x_bearing, y_bearing, width, height;
} glyph_extents;

static struct {
    void *(*blob_create_from_file)(const char *);
    void (*blob_destroy)(void *);
    void *(*face_create)(void *, unsigned);
    unsigned (*face_get_glyph_count)(void *);
    void (*face_destroy)(void *);
    void *(*font_create)(void *);
    void (*font_destroy)(void *);
    void (*font_set_scale)(void *, int, int);
    void (*ot_font_set_funcs)(void *);
    int (*font_get_glyph_extents)(void *, uint32_t, glyph_extents *);
    void *(*buffer_create)(void);
    void (*buffer_destroy)(void *);
    void (*buffer_add_codepoints)(void *, const uint32_t *, int, unsigned, int);
    void (*buffer_guess_segment_properties)(void *);
    void (*buffer_set_flags)(void *, int);
    glyph_info *(*buffer_get_glyph_infos)(void *, unsigned *);
    glyph_position *(*buffer_get_glyph_positions)(void *, unsigned *);
    void (*shape)(void *, void *, const void *, unsigned);
} hb;

static bool load(void) {
    static int state; // 0 not tried, 1 there, -1 not
    if (state) return state > 0;
    state = -1;
#ifdef __APPLE__
    void *lib = dlopen("/opt/homebrew/lib/libharfbuzz.0.dylib", RTLD_NOW | RTLD_LOCAL);
    if (!lib) lib = dlopen("/usr/local/lib/libharfbuzz.0.dylib", RTLD_NOW | RTLD_LOCAL);
#else
    void *lib = dlopen("libharfbuzz.so.0", RTLD_NOW | RTLD_LOCAL);
#endif
    if (!lib) return false;
    const struct {
        void **fn;
        const char *name;
    } fns[] = {
        {(void **)&hb.blob_create_from_file, "hb_blob_create_from_file"},
        {(void **)&hb.blob_destroy, "hb_blob_destroy"},
        {(void **)&hb.face_create, "hb_face_create"},
        {(void **)&hb.face_get_glyph_count, "hb_face_get_glyph_count"},
        {(void **)&hb.face_destroy, "hb_face_destroy"},
        {(void **)&hb.font_create, "hb_font_create"},
        {(void **)&hb.font_destroy, "hb_font_destroy"},
        {(void **)&hb.font_set_scale, "hb_font_set_scale"},
        {(void **)&hb.ot_font_set_funcs, "hb_ot_font_set_funcs"},
        {(void **)&hb.font_get_glyph_extents, "hb_font_get_glyph_extents"},
        {(void **)&hb.buffer_create, "hb_buffer_create"},
        {(void **)&hb.buffer_destroy, "hb_buffer_destroy"},
        {(void **)&hb.buffer_add_codepoints, "hb_buffer_add_codepoints"},
        {(void **)&hb.buffer_guess_segment_properties, "hb_buffer_guess_segment_properties"},
        {(void **)&hb.buffer_set_flags, "hb_buffer_set_flags"},
        {(void **)&hb.buffer_get_glyph_infos, "hb_buffer_get_glyph_infos"},
        {(void **)&hb.buffer_get_glyph_positions, "hb_buffer_get_glyph_positions"},
        {(void **)&hb.shape, "hb_shape"},
    };
    for (size_t i = 0; i < sizeof fns / sizeof *fns; i++) {
        *fns[i].fn = dlsym(lib, fns[i].name);
        if (!*fns[i].fn) return false; // too old
    }
    state = 1;
    return true;
}

bool gtty_shape_supported(void) { return load(); }

// The fonts asked for, kept open (gtty has a handful of fallback fonts).
static void *font_of(const char *path) {
    static struct {
        char path[1024];
        void *font; // NULL: can't be read
    } fonts[8];
    static int count;
    for (int i = 0; i < count; i++)
        if (strcmp(fonts[i].path, path) == 0) return fonts[i].font;
    if (count == 8 || strlen(path) >= sizeof fonts[0].path) return NULL;
    void *font = NULL;
    void *blob = hb.blob_create_from_file(path);
    void *face = hb.face_create(blob, 0);
    hb.blob_destroy(blob);
    if (hb.face_get_glyph_count(face) > 0) {
        font = hb.font_create(face);
        hb.ot_font_set_funcs(font);
    }
    hb.face_destroy(face);
    strcpy(fonts[count].path, path);
    fonts[count++].font = font;
    return font;
}

int gtty_shape(const char *path, const uint32_t *cps, int n, float px, gtty_glyph *out, int cap, float *advance) {
    if (n <= 0 || !load()) return 0;
    void *font = font_of(path);
    if (!font) return 0;
    const float unit = 64; // positions in 1/64 pixel
    hb.font_set_scale(font, (int)(px * unit), (int)(px * unit));
    void *buf = hb.buffer_create();
    hb.buffer_add_codepoints(buf, cps, n, 0, n);
    hb.buffer_guess_segment_properties(buf);
    hb.buffer_set_flags(buf, 8 /* HB_BUFFER_FLAG_REMOVE_DEFAULT_IGNORABLES */);
    hb.shape(font, buf, NULL, 0);
    unsigned len = 0, plen = 0;
    const glyph_info *info = hb.buffer_get_glyph_infos(buf, &len);
    const glyph_position *pos = hb.buffer_get_glyph_positions(buf, &plen);
    int got = len == plen && len <= (unsigned)cap ? (int)len : 0;
    float x = 0, y = 0;
    for (int i = 0; i < got; i++) {
        if (info[i].codepoint == 0) { // not in the font
            got = 0;
            break;
        }
        glyph_extents e = {0};
        hb.font_get_glyph_extents(font, info[i].codepoint, &e);
        out[i].glyph = info[i].codepoint;
        out[i].x = x + (pos[i].x_offset + e.x_bearing) / unit;
        out[i].y = y + (pos[i].y_offset + e.y_bearing) / unit;
        x += pos[i].x_advance / unit;
        y += pos[i].y_advance / unit;
    }
    *advance = x;
    hb.buffer_destroy(buf);
    return got;
}

#ifndef __APPLE__
uint32_t *gtty_cluster_draw(const char *font, const uint32_t *cps, int n, float px, bool emoji, int *w, int *h) {
    (void)font, (void)cps, (void)n, (void)px, (void)emoji, (void)w, (void)h;
    return NULL;
}
#endif
