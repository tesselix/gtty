// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

// gtty_cluster_draw with CoreText. See gtty_shape.h.

#include "gtty_shape.h"

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdlib.h>

static CTFontRef open_font(const char *path, CGFloat px) {
    NSURL *url = [NSURL fileURLWithPath:@(path)];
    NSArray *found = CFBridgingRelease(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)url));
    if (found.count == 0) return NULL;
    return CTFontCreateWithFontDescriptor((__bridge CTFontDescriptorRef)found[0], px, NULL);
}

uint32_t *gtty_cluster_draw(const char *path, const uint32_t *cps, int n, float px, bool emoji, int *w, int *h) {
    @autoreleasepool {
        NSString *text = [[NSString alloc] initWithBytes:cps length:(NSUInteger)n * 4 encoding:NSUTF32LittleEndianStringEncoding];
        if (!text) return NULL;
        CTFontRef font = open_font(path, px);
        if (!font) return NULL;
        CGColorRef white = CGColorCreateGenericRGB(1, 1, 1, 1);
        NSDictionary *look = @{(id)kCTFontAttributeName : (__bridge id)font, (id)kCTForegroundColorAttributeName : (__bridge id)white};
        CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)[[NSAttributedString alloc] initWithString:text attributes:look]);

        CGFloat ascent = ceil(CTFontGetAscent(font)), descent = ceil(CTFontGetDescent(font));
        CGFloat x = 0, y = descent;
        double advance = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
        int width = (int)ceil(advance);
        int height = (int)(ascent + descent);
        if (emoji) { // a canvas with room on every side; the caller cuts it
            width = height = (int)ceil(px * 2);
            x = y = floor(px / 2);
        }
        uint32_t *pixels = NULL;
        CGContextRef ctx = NULL;
        if (width > 0 && height > 0 && width <= 4096 && height <= 4096) pixels = calloc((size_t)width * height, 4);
        if (pixels) {
            CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            ctx = CGBitmapContextCreate(pixels, width, height, 8, (size_t)width * 4, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
            CGColorSpaceRelease(space);
        }
        bool drawn = false;
        if (ctx) {
            CGContextSetShouldSmoothFonts(ctx, false); // no colored edges
            // One emoji is about 1.25 px wide. No wider: one picture (which can
            // be two glyphs: couples with two skin tones are drawn as
            // halves). Wider: the font has none for all of it.
            if (!emoji || advance < px * 1.6) {
                CGContextSetTextPosition(ctx, x, y);
                CTLineDraw(line, ctx);
                drawn = true;
            } else if (CFArrayGetCount(CTLineGetGlyphRuns(line)) > 0) {
                // Only the first emoji, then.
                CTRunRef run = CFArrayGetValueAtIndex(CTLineGetGlyphRuns(line), 0);
                CTFontRef used = CFDictionaryGetValue(CTRunGetAttributes(run), kCTFontAttributeName);
                CGGlyph glyph = 0;
                CTRunGetGlyphs(run, CFRangeMake(0, 1), &glyph);
                CGContextSetFillColorWithColor(ctx, white);
                if (glyph != 0 && used) {
                    CTFontDrawGlyphs(used, &glyph, &(CGPoint){x, y}, 1, ctx);
                    drawn = true;
                }
            }
            CGContextRelease(ctx);
        }
        CFRelease(line);
        CGColorRelease(white);
        CFRelease(font);
        if (!drawn) {
            free(pixels);
            return NULL;
        }
        *w = width;
        *h = height;
        return pixels;
    }
}
