// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

//! Synchronized output (DEC mode 2026): a program puts `ESC[?2026h` before
//! a redraw and `ESC[?2026l` after it. The screen is changed in place, so
//! what comes between the two waits here and reaches the screen in one go:
//! a half-drawn frame is never shown. Never for long: the caller lets go
//! (`release`) after `max_ms`, and `take` does at `max_bytes`; from then
//! on the output is shown as it comes, until the next frame starts.

const std = @import("std");
const Screen = @import("Screen.zig");

const FrameHold = @This();

/// A frame that isn't finished is shown as it is after this long.
pub const max_ms = 150;
/// … or once it is this big.
pub const max_bytes = 4 * 1024 * 1024;
/// A buffer that grew past this is given back after its frame.
const keep_bytes = 256 * 1024;

const end_seq = "\x1b[?2026l";

held: std.ArrayList(u8) = .empty,
/// When the frame being held started.
since_ms: u64 = 0,

pub fn deinit(h: *FrameHold, gpa: std.mem.Allocator) void {
    h.held.deinit(gpa);
}

/// The program's output, as it comes: to the screen, or held while a frame
/// is open (`Screen.sync`). True: the screen got some of it.
pub fn take(h: *FrameHold, gpa: std.mem.Allocator, s: *Screen, bytes: []const u8, now: u64) bool {
    var fed = false;
    var rest = bytes;
    while (rest.len > 0) {
        if (!s.sync) {
            const n = s.feedToSync(rest);
            rest = rest[n..];
            fed = true;
            if (s.sync) h.since_ms = now;
            continue;
        }
        // The end can be split over two reads: look from a little before.
        const from = h.held.items.len -| (end_seq.len - 1);
        h.held.appendSlice(gpa, rest) catch {
            _ = h.release(gpa, s);
            continue; // no memory: shown as it comes
        };
        if (std.mem.indexOfPos(u8, h.held.items, from, end_seq)) |i| {
            const after = h.held.items.len - (i + end_seq.len);
            h.held.shrinkRetainingCapacity(i + end_seq.len);
            rest = rest[rest.len - after ..];
        } else {
            rest = rest[rest.len..];
            if (h.held.items.len < max_bytes) break;
        }
        fed = h.release(gpa, s) or fed;
    }
    return fed;
}

/// The frame has been open too long.
pub fn late(h: *const FrameHold, s: *const Screen, now: u64) bool {
    return s.sync and now -| h.since_ms >= max_ms;
}

/// What is held goes to the screen, the frame is over (the rest of one cut
/// short is shown as it comes). True: there was something.
pub fn release(h: *FrameHold, gpa: std.mem.Allocator, s: *Screen) bool {
    const any = h.held.items.len > 0;
    if (any) s.feed(h.held.items);
    s.sync = false;
    if (h.held.capacity > keep_bytes) h.held.clearAndFree(gpa) else h.held.clearRetainingCapacity();
    return any;
}

const t = std.testing;

fn expectText(s: *const Screen, want: []const u8) !void {
    const got = try s.plainText(t.allocator);
    defer t.allocator.free(got);
    try t.expectEqualStrings(want, std.mem.trimEnd(u8, got, "\n"));
}

test "a frame is shown whole, however it is cut" {
    const out = "old\x1b[?2026h\x1b[2J\x1b[Hnew\x1b[?2026l+\x1b[?2026h\x1b[2J\x1b[Hlast\x1b[?2026l!";
    for (1..out.len + 1) |step| {
        var s = Screen.init(t.allocator);
        defer s.deinit();
        s.resize(20, 4);
        var h: FrameHold = .{};
        defer h.deinit(t.allocator);
        var i: usize = 0;
        while (i < out.len) : (i += step) {
            const part = out[i..@min(i + step, out.len)];
            const fed = h.take(t.allocator, &s, part, 0);
            // Every byte is on the screen or held, in order.
            try t.expectEqual(@as(u64, @min(i + step, out.len)), s.fed + h.held.items.len);
            if (s.sync and step == 1 and h.held.items.len > 0) try t.expect(!fed);
        }
        try t.expect(!s.sync);
        try t.expectEqual(@as(usize, 0), h.held.items.len);
        const got = try s.plainText(t.allocator);
        defer t.allocator.free(got);
        try t.expect(std.mem.indexOf(u8, got, "last!") != null);
    }
}

test "nothing of an open frame shows until it is late" {
    var s = Screen.init(t.allocator);
    defer s.deinit();
    s.resize(20, 4);
    var h: FrameHold = .{};
    defer h.deinit(t.allocator);
    try t.expect(h.take(t.allocator, &s, "a\x1b[?2026hb", 1000));
    try expectText(&s, "a");
    try t.expect(!h.take(t.allocator, &s, "c", 1100));
    try t.expect(!h.late(&s, 1149));
    try t.expect(h.late(&s, 1150));
    try t.expect(h.release(t.allocator, &s));
    try expectText(&s, "abc");
    // The rest of that frame comes as it is; its end changes nothing.
    try t.expect(h.take(t.allocator, &s, "d\x1b[?2026le", 1200));
    try expectText(&s, "abcde");
    try t.expect(!h.late(&s, 9999));
}

test "a frame that never ends is let go at its limit" {
    var s = Screen.init(t.allocator);
    defer s.deinit();
    s.resize(20, 4);
    s.max_lines = 10;
    var h: FrameHold = .{};
    defer h.deinit(t.allocator);
    _ = h.take(t.allocator, &s, "\x1b[?2026h", 0);
    const part = "x\r\n" ** 8192;
    var n: usize = 0;
    while (s.sync) : (n += part.len) _ = h.take(t.allocator, &s, part, 0);
    try t.expect(n >= max_bytes and n < max_bytes + part.len);
    try t.expectEqual(@as(usize, 0), h.held.capacity);
    try t.expectEqual(@as(u64, n + 8), s.fed);
}
