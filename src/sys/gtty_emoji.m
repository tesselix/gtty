// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

// macOS: the Character Viewer (see gtty_emoji.h). Its popover takes the
// key focus from gtty's window; SDL then removes its own text input view
// and drops text that still comes. So the popover gets a text client of
// gtty's: an empty view, first responder while it opens. When the window is
// key again SDL puts its view back and typing goes on as before.
#import <Cocoa/Cocoa.h>
#include <SDL3/SDL.h>
#include <string.h>
#include "gtty_emoji.h"

static char picked[256];
static size_t picked_len;

@interface GttyEmojiClient : NSView <NSTextInputClient>
@property NSRect cursor; // in the window, from the bottom left
@end

@implementation GttyEmojiClient
- (BOOL)acceptsFirstResponder {
    return YES;
}
// SDL reads the keys from the app's events; nothing to do (or beep) here.
- (void)keyDown:(NSEvent *)event {
    (void)event;
}
- (void)insertText:(id)string replacementRange:(NSRange)range {
    (void)range;
    NSString *s = [string isKindOfClass:[NSAttributedString class]] ? [string string] : string;
    const char *u = [s UTF8String];
    size_t n = u ? strlen(u) : 0;
    if (n == 0 || picked_len + n > sizeof picked) return;
    memcpy(picked + picked_len, u, n);
    picked_len += n;
}
- (void)doCommandBySelector:(SEL)selector {
    (void)selector;
}
- (void)setMarkedText:(id)string selectedRange:(NSRange)selected replacementRange:(NSRange)range {
    (void)string; (void)selected; (void)range;
}
- (void)unmarkText {
}
- (NSRange)selectedRange {
    return NSMakeRange(0, 0);
}
- (NSRange)markedRange {
    return NSMakeRange(NSNotFound, 0);
}
- (BOOL)hasMarkedText {
    return NO;
}
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actual {
    (void)range; (void)actual;
    return nil;
}
- (NSArray<NSAttributedStringKey> *)validAttributesForMarkedText {
    return @[];
}
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actual {
    if (actual) *actual = range;
    return [[self window] convertRectToScreen:self.cursor];
}
- (NSUInteger)characterIndexForPoint:(NSPoint)point {
    (void)point;
    return 0;
}
@end

static GttyEmojiClient *client;

bool gtty_emoji_supported(void) {
    return true;
}

int gtty_emoji_open(void *window, float x, float y, float w, float h) {
    @autoreleasepool {
        NSWindow *win = (__bridge NSWindow *)SDL_GetPointerProperty(SDL_GetWindowProperties((SDL_Window *)window), SDL_PROP_WINDOW_COCOA_WINDOW_POINTER, NULL);
        NSView *content = [win contentView];
        if (content == nil) return -1;
        if (client == nil) client = [[GttyEmojiClient alloc] initWithFrame:NSZeroRect];
        if ([client superview] != content) [content addSubview:client];
        client.cursor = NSMakeRect(x, [content bounds].size.height - y - h, w, h);
        [win makeFirstResponder:client];
        [NSApp orderFrontCharacterPalette:nil];
    }
    return 0;
}

size_t gtty_emoji_take(char *out, size_t cap) {
    size_t n = picked_len;
    if (n == 0 || n > cap) return 0;
    memcpy(out, picked, n);
    picked_len = 0;
    return n;
}
