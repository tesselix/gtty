// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

// Drag and drop of files between gtty and other apps.
//
// Out of gtty (a held file name, a files window row): as if dragged from
// the file manager; the drop target decides copy / move / link.
//   macOS: NSDraggingSession from the window's content view.
//   Linux: Wayland only (wl_data_device): gtty's own wl_pointer on SDL's
//   connection, on a private event queue, gives the serial of the button
//   press that start_drag needs (SDL keeps its own). libwayland-client is
//   loaded at run time. Under X11 drag and drop is off.
// Into gtty: SDL's drop events (App), only where
// gtty_drag_supported(). From one job window to another: gtty's own drag
// dropped on its own window (gtty_drag_take_drop).
#pragma once
#include <stdbool.h>

// Once, after gtty's first window exists (Wayland: connect to SDL's
// display, find the seat and the data device manager).
void gtty_drag_init(void *sdl_window);

// Drag and drop works here (macOS; Linux under Wayland).
bool gtty_drag_supported(void);

// Each frame (Wayland: gtty's own events: the press serial, the drag
// source's requests).
void gtty_drag_tick(void);

// Start dragging the `n` files `paths` (absolute) together from SDL window
// `sdl_window`; the left button must be down. False: nothing started.
bool gtty_drag_files(void *sdl_window, const char *const *paths, int n);

// A drag started by gtty is still going (App takes its drops on gtty
// from what it dragged, not from SDL's drop data).
bool gtty_drag_active(void);

// The last drag gtty started was dropped on gtty's own window (once:
// cleared by the call). macOS: the session ended with an operation inside
// the window; Wayland: gtty's data device saw the drop. `move`: a move
// (the default), false when the copy key was held at the drop (macOS: the
// session ended with the copy operation, what ⌥ leaves).
bool gtty_drag_take_drop(bool *move);

// The key that makes a drop between job windows a copy (a move without
// it) is held now: macOS ⌥, read from the system (SDL's state doesn't
// follow keys during a drag), as in Finder; Linux Ctrl, the usual
// drag-and-drop copy key there.
bool gtty_drag_copy_key(void);

// gtty's own drag is over a folder it can be dropped into (an outlined
// folder name in a job window): macOS shows the file over a folder instead
// of its icon. Linux: nothing (the drag has no picture of gtty's).
void gtty_drag_over_folder(bool on);

// macOS runs gtty's own drag in AppKit's loop: gtty's loop, and SDL's drop
// events, wait until it ends. `cb` is called on each move of it instead:
// (x, y) in the window's points from its top-left, (-1, -1) outside the
// window; it returns whether the drag is over a folder it can go into
// (the picture changes). Linux: never called (SDL's events come).
void gtty_drag_on_move(bool (*cb)(void *ctx, float x, float y), void *ctx);

// The drop events now handled are from gtty's own drag: it is still going,
// or it was dropped on gtty and gtty_drag_take_drop hasn't taken it yet
// (macOS: SDL's events of the drag come after it ended).
bool gtty_drag_ours(void);

// Job windows dragged between gttys under Wayland (macOS / X11 find the
// window under the mouse instead, gtty_window_at). A Wayland client
// can't see other windows, so the drag is a real drag and drop offering
// only "application/x-gtty-window" (no other app takes it): a gtty's
// data device takes the drop and reads the payload (the source gtty's
// socket and the window), then asks for the window over that socket.
enum {
    GTTY_WDRAG_NONE = 0,     // nothing (yet)
    GTTY_WDRAG_TAKEN = 1,    // dropped on a gtty: it asks for the window
    GTTY_WDRAG_OUTSIDE = 2,  // let go where no gtty took it
    GTTY_WDRAG_CANCELLED = 3 // the drag was called off (Esc)
};
// Start the drag from `sdl_window` (the left button down) with `payload`.
bool gtty_wdrag_start(void *sdl_window, const char *payload);
// How the last window drag ended (once; GTTY_WDRAG_NONE while it lasts).
int gtty_wdrag_result(void);
// A gtty window is being dragged over this gtty's window now: where
// (window coordinates, points). Its payload comes only with the drop.
bool gtty_wdrag_hover(double *x, double *y);
// A gtty window dropped on this gtty's window (once): its payload and
// where (window coordinates, points).
bool gtty_wdrag_take_incoming(char *buf, int cap, double *x, double *y);
