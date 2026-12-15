// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

// macOS: drag a file out of gtty's window (see gtty_drag.h).
#import <Cocoa/Cocoa.h>
#include <SDL3/SDL.h>
#include "gtty_drag.h"

@interface GttyDragSource : NSObject <NSDraggingSource>
@end

static bool active, dropped, dropped_move;
static NSWindow *drag_win;

// The drag's pictures: each item's file icon, drawn into a folder while
// over a folder it can be dropped into, animated (`anim_ms`: the file
// shrinks onto the folder's front while the folder grows behind it; back
// when it leaves). AppKit holds gtty's loop during the drag, so a timer
// in the run loop's common modes drives the animation.
static NSMutableArray *file_icons;
static bool want_folder;
static CGFloat anim_t;   // 0: the file alone, 1: in the folder
static double anim_last; // the timer's last tick (s)
static NSTimer *anim_timer;
// The session while it runs: AppKit's, not retained (it lives until
// endedAtPoint, which clears this).
static NSDraggingSession *cur_session;

// gtty's callback on each move of its own drag (see gtty_drag_on_move).
static bool (*move_cb)(void *ctx, float x, float y);
static void *move_ctx;

static const CGFloat icon_px = 32;   // the file's icon (small: the name under the pointer stays visible)
static const CGFloat folder_px = 44; // the folder with the file in it
static const double anim_ms = 180;

static CGFloat lerp(CGFloat a, CGFloat b, CGFloat t) { return a + (b - a) * t; }

// Step `t` (0…1, eased here) of the picture: `px` square; the folder grows
// from the bottom center, the file goes from filling the square to small
// on the folder's front. Autoreleased.
static NSImage *stepImage(NSImage *file, CGFloat t, CGFloat px) {
    CGFloat e = 1 - (1 - t) * (1 - t) * (1 - t); // ease-out cubic
    NSImage *img = [[[NSImage alloc] initWithSize:NSMakeSize(px, px)] autorelease];
    [img lockFocus];
    if (e > 0.01) {
        CGFloat fs = px * lerp(0.3, 1, e);
        [[NSImage imageNamed:NSImageNameFolder] drawInRect:NSMakeRect((px - fs) / 2, 0, fs, fs)];
    }
    CGFloat f = px * lerp(1, 0.42, e);
    CGFloat x = lerp(0, (px - f) / 2, e);
    CGFloat y = lerp(0, px * 0.2, e);
    [file drawInRect:NSMakeRect(x, y, f, f)];
    [img unlockFocus];
    return img;
}

// Show step `anim_t` on every item (its top-left corner kept, by the
// pointer).
static void showStep(void) {
    if (cur_session == nil) return;
    NSArray *icons = file_icons;
    CGFloat t = anim_t;
    CGFloat px = lerp(icon_px, folder_px, 1 - (1 - t) * (1 - t) * (1 - t));
    [cur_session enumerateDraggingItemsWithOptions:0
                                           forView:nil
                                           classes:@[ [NSPasteboardItem class] ]
                                     searchOptions:@{}
                                        usingBlock:^(NSDraggingItem *item, NSInteger i, BOOL *stop) {
                                            (void)stop;
                                            if (i < 0 || (NSUInteger)i >= [icons count]) return;
                                            NSRect fr = [item draggingFrame];
                                            NSRect r = NSMakeRect(fr.origin.x, NSMaxY(fr) - px, px, px);
                                            [item setDraggingFrame:r contents:stepImage(icons[(NSUInteger)i], t, px)];
                                        }];
}

static void stopAnim(void) {
    [anim_timer invalidate];
    anim_timer = nil; // the run loop held it
}

// Start the animation toward `want_folder` (nothing when it is there).
static void applyIcons(void);

@implementation GttyDragSource
- (void)draggingSession:(NSDraggingSession *)session
           endedAtPoint:(NSPoint)point
              operation:(NSDragOperation)operation {
    (void)session;
    // Dropped (an operation) on gtty's own window: from one job window to
    // another. A move unless ⌥ made it a copy (the system narrows the
    // operations to copy while ⌥ is held, and shows the "+" badge).
    if (operation != NSDragOperationNone && drag_win != nil && NSPointInRect(point, [drag_win frame])) {
        dropped = true;
        dropped_move = operation != NSDragOperationCopy;
    }
    active = false;
    want_folder = false;
    anim_t = 0;
    stopAnim();
    cur_session = nil;
}

- (void)animTick:(NSTimer *)t {
    (void)t;
    double now = [[NSProcessInfo processInfo] systemUptime];
    CGFloat step = (CGFloat)((now - anim_last) * 1000 / anim_ms);
    anim_last = now;
    CGFloat to = want_folder ? 1 : 0;
    anim_t = to > anim_t ? MIN(to, anim_t + step) : MAX(to, anim_t - step);
    showStep();
    if (anim_t == to) stopAnim();
}

// AppKit runs the drag in its own loop: gtty's main loop (and SDL's
// drop events) wait until it ends, so gtty follows the drag from here.
- (void)draggingSession:(NSDraggingSession *)s movedToPoint:(NSPoint)point {
    if (move_cb != NULL && drag_win != nil) {
        float x = -1, y = -1;
        if (NSPointInRect(point, [drag_win frame])) {
            NSView *v = [drag_win contentView];
            NSPoint vp = [v convertPoint:[drag_win convertPointFromScreen:point] fromView:nil];
            x = (float)vp.x;
            y = (float)([v isFlipped] ? vp.y : NSHeight([v bounds]) - vp.y);
        }
        want_folder = move_cb(move_ctx, x, y);
    }
    (void)s;
    applyIcons();
}

// Out of gtty: whatever the target takes (Finder: move on the same disk,
// copy to another, as with a drag from Finder). Inside gtty: generic (a
// move into another job window's folder, the default; ⌘ leaves it too) or
// copy (what ⌥ leaves).
- (NSDragOperation)draggingSession:(NSDraggingSession *)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    (void)session;
    if (context == NSDraggingContextWithinApplication) return NSDragOperationCopy | NSDragOperationGeneric;
    return NSDragOperationCopy | NSDragOperationMove | NSDragOperationLink | NSDragOperationGeneric;
}
@end

static GttyDragSource *source;

static void applyIcons(void) {
    if (cur_session == nil || anim_timer != nil) return;
    if (anim_t == (want_folder ? 1 : 0)) return;
    anim_last = [[NSProcessInfo processInfo] systemUptime];
    anim_timer = [NSTimer timerWithTimeInterval:1.0 / 60
                                         target:source
                                       selector:@selector(animTick:)
                                       userInfo:nil
                                        repeats:YES];
    [[NSRunLoop currentRunLoop] addTimer:anim_timer forMode:NSRunLoopCommonModes];
}

void gtty_drag_init(void *sdl_window) { (void)sdl_window; }
bool gtty_drag_supported(void) { return true; }
void gtty_drag_tick(void) {}
bool gtty_drag_active(void) { return active; }
bool gtty_drag_take_drop(bool *move) {
    bool d = dropped;
    if (move) *move = dropped_move;
    dropped = false;
    return d;
}
bool gtty_drag_copy_key(void) { return ([NSEvent modifierFlags] & NSEventModifierFlagOption) != 0; }

void gtty_drag_over_folder(bool on) {
    want_folder = on;
    applyIcons();
}

void gtty_drag_on_move(bool (*cb)(void *ctx, float x, float y), void *ctx) {
    move_cb = cb;
    move_ctx = ctx;
}

bool gtty_drag_ours(void) { return active || dropped; }

bool gtty_drag_files(void *sdl_window, const char *const *paths, int n) {
    @autoreleasepool {
        SDL_PropertiesID props = SDL_GetWindowProperties((SDL_Window *)sdl_window);
        NSWindow *win = (NSWindow *)SDL_GetPointerProperty(props, SDL_PROP_WINDOW_COCOA_WINDOW_POINTER, NULL);
        if (win == nil || paths == NULL || n <= 0) return false;
        NSView *view = [win contentView];
        if (source == nil) source = [[GttyDragSource alloc] init];

        // The drag needs the mouse event it starts from: the current one
        // if it is the button / drag, else one made at the mouse.
        NSPoint loc = [win mouseLocationOutsideOfEventStream];
        NSEvent *ev = [NSApp currentEvent];
        if (ev == nil || [ev window] != win ||
            ([ev type] != NSEventTypeLeftMouseDragged && [ev type] != NSEventTypeLeftMouseDown)) {
            ev = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged
                                    location:loc
                               modifierFlags:0
                                   timestamp:[[NSProcessInfo processInfo] systemUptime]
                                windowNumber:[win windowNumber]
                                     context:nil
                                 eventNumber:0
                                  clickCount:1
                                    pressure:1.0];
        }

        // One item per file (its URL and Finder icon), fanned out a little,
        // below and right of the pointer (what is under it stays visible).
        NSPoint at = [view convertPoint:loc fromView:nil];
        NSMutableArray *items = [NSMutableArray arrayWithCapacity:n];
        [file_icons release];
        file_icons = [[NSMutableArray alloc] initWithCapacity:n];
        for (int i = 0; i < n; i++) {
            NSString *p = paths[i] ? [NSString stringWithUTF8String:paths[i]] : nil;
            if (p == nil) continue;
            NSURL *url = [NSURL fileURLWithPath:p];
            NSDraggingItem *item = [[[NSDraggingItem alloc] initWithPasteboardWriter:url] autorelease];
            NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFile:p];
            [icon setSize:NSMakeSize(icon_px, icon_px)];
            CGFloat off = 6 * (CGFloat)(i < 5 ? i : 5);
            [item setDraggingFrame:NSMakeRect(at.x + 8 + off, at.y - 18 - icon_px - off, icon_px, icon_px) contents:icon];
            [items addObject:item];
            [file_icons addObject:icon];
        }
        if ([items count] == 0) return false;
        NSDraggingSession *s = [view beginDraggingSessionWithItems:items event:ev source:source];
        [s setAnimatesToStartingPositionsOnCancelOrFail:YES];
        if (s != nil) {
            active = true;
            dropped = false;
            drag_win = win;
            want_folder = false;
            anim_t = 0;
            stopAnim();
            cur_session = s;
        }
        return s != nil;
    }
}

// Window drags between gttys: macOS finds the window under the mouse
// instead (gtty_window_at); these are Wayland's.
bool gtty_wdrag_start(void *sdl_window, const char *payload) {
    (void)sdl_window, (void)payload;
    return false;
}
int gtty_wdrag_result(void) { return GTTY_WDRAG_NONE; }
bool gtty_wdrag_take_incoming(char *buf, int cap, double *x, double *y) {
    (void)buf, (void)cap, (void)x, (void)y;
    return false;
}
bool gtty_wdrag_hover(double *x, double *y) {
    (void)x, (void)y;
    return false;
}
