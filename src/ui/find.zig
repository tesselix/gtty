// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

//! Find in a job window (⌘F): which cells of a screen row are part of a
//! match of the text typed in the find box. Any case; a match may run over
//! rows that wrapped at the edge. Only from `min_len` characters on (one
//! letter would light up half the screen). `scan` goes over all the text in
//! memory: how many matches, and the ones next to the current one.

const std = @import("std");
const Screen = @import("../core/Screen.zig");
const wcwidth = @import("../core/wcwidth.zig");

pub const min_len = 2;

/// Rows of a wrapped line looked at on each side of the row (longer
/// matches across more rows are not found).
const wrap_rows = 4;
const max_chars = 8192;

/// The same letter in any case (ASCII, Latin-1, Greek, Cyrillic).
pub fn fold(cp: u21) u21 {
    return switch (cp) {
        'A'...'Z', 0xc0...0xd6, 0xd8...0xde, 0x391...0x3a9, 0x410...0x42f => cp + 0x20,
        0x400...0x40f => cp + 0x50,
        else => cp,
    };
}

/// Every match of `query` in `chars` (folded already): `hit[i]` set for
/// each character inside one (overlapping ones too). The number of
/// matches.
pub fn mark(chars: []const u21, query: []const u21, hit: []bool) usize {
    @memset(hit[0..chars.len], false);
    if (query.len < min_len or query.len > chars.len) return 0;
    var n: usize = 0;
    var i: usize = 0;
    while (i + query.len <= chars.len) : (i += 1) {
        for (query, 0..) |q, k| {
            if (fold(chars[i + k]) != fold(q)) break;
        } else {
            @memset(hit[i..][0..query.len], true);
            n += 1;
        }
    }
    return n;
}

/// The characters of a cell a match can have: its own, and with mode 2027
/// (one cell for 👍🏽, 🇮🇱, a family) the others that would have cells of their
/// own without it. Zero-width ones are left out, as ever.
fn charsOf(s: *const Screen, cell: *const Screen.Cell, buf: *[Screen.max_marks + 1]u21) []const u21 {
    if (cell.cp == 0) return &.{}; // a wide character's spacer, a pad
    buf[0] = cell.cp;
    var n: usize = 1;
    if (Screen.isWhole(cell.extra)) for (s.marksOf(&cell.extra)) |m| {
        if (wcwidth.width(m) == 0) continue;
        buf[n] = m;
        n += 1;
    };
    return buf[0..n];
}

/// The cells of `row` inside a match of `query`: `cols[col]` set (cells
/// past `cols.len` are left out). The number of matches that start on the
/// row.
pub fn rowHits(s: *const Screen, row: usize, query: []const u21, cols: []bool) usize {
    @memset(cols, false);
    if (query.len < min_len or row >= s.lines.items.len) return 0;
    // The row's line: the rows before that wrapped into it, and the rows
    // it wraps onto.
    var first = row;
    while (first > 0 and row - first < wrap_rows and s.isWrapped(first - 1)) first -= 1;
    var last = row;
    while (last + 1 < s.lines.items.len and last - row < wrap_rows and s.isWrapped(last)) last += 1;

    var chars: [max_chars]u21 = undefined;
    var at: [max_chars]struct { row: u32, col: u16, wide: bool } = undefined;
    var hit: [max_chars]bool = undefined;
    var n: usize = 0;
    var r = first;
    while (r <= last) : (r += 1) {
        for (s.lines.items[r].items, 0..) |*cell, col| {
            var buf: [Screen.max_marks + 1]u21 = undefined;
            for (charsOf(s, cell, &buf)) |cp| {
                if (n == max_chars) break;
                chars[n] = cp;
                at[n] = .{ .row = @intCast(r), .col = @intCast(@min(col, std.math.maxInt(u16))), .wide = cell.attrs.wide };
                n += 1;
            }
        }
    }
    _ = mark(chars[0..n], query, &hit);
    var starts: usize = 0;
    for (0..n) |i| {
        if (!hit[i] or at[i].row != row) continue;
        if (startsAt(chars[0..n], i, query)) starts += 1;
        const c0: usize = at[i].col;
        const c1 = c0 + @as(usize, if (at[i].wide) 2 else 1);
        var col = c0;
        while (col < c1 and col < cols.len) : (col += 1) cols[col] = true;
    }
    return starts;
}

fn startsAt(chars: []const u21, i: usize, query: []const u21) bool {
    if (i + query.len > chars.len) return false;
    for (query, 0..) |q, k| if (fold(chars[i + k]) != fold(q)) return false;
    return true;
}

/// What `scan` found around a place in the text.
pub const Scan = struct {
    /// Matches in all the text in memory.
    total: usize = 0,
    /// Matches that start before the place.
    before: usize = 0,
    /// One starts right at it.
    here: bool = false,
    first: ?Screen.TextPos = null,
    last: ?Screen.TextPos = null,
    /// The nearest ones above and below it (not the one at it).
    prev: ?Screen.TextPos = null,
    next: ?Screen.TextPos = null,
};

/// Every match of `query` in the window's text, seen from `at` (null: from
/// the end). One pass; nothing is copied.
pub fn scan(s: *const Screen, query: []const u21, at: ?Screen.TextPos) Scan {
    var out: Scan = .{};
    if (query.len < min_len) return out;
    const q0 = fold(query[0]);
    var line = s.line_base;
    var off: u32 = 0;
    // A line whose start was dropped has no position: skipped.
    var partial = s.head_partial;
    for (s.lines.items, 0..) |l, row| {
        if (!partial) for (l.items, 0..) |cell, col| {
            if (cell.cp == 0 or (fold(cell.cp) != q0 and !Screen.isWhole(cell.extra))) continue;
            if (matchEnd(s, row, col, query) == null) continue;
            const pos: Screen.TextPos = .{ .line = line, .col = off + @as(u32, @intCast(col)) };
            out.total += 1;
            if (out.first == null) out.first = pos;
            out.last = pos;
            const a = at orelse {
                out.before += 1;
                out.prev = pos;
                continue;
            };
            if (pos.before(a)) {
                out.before += 1;
                out.prev = pos;
            } else if (std.meta.eql(pos, a)) {
                out.here = true;
            } else if (out.next == null) out.next = pos;
        };
        if (s.isWrapped(row)) {
            off += @intCast(l.items.len);
        } else {
            off = 0;
            line += 1;
            partial = false;
        }
    }
    return out;
}

/// The end (row, column after the last cell) of the match of `query` that
/// starts at cell (row, col), over wrapped rows; null: none starts there.
pub fn matchEnd(s: *const Screen, row: usize, col: usize, query: []const u21) ?Screen.Pos {
    var buf: [Screen.max_marks + 1]u21 = undefined;
    const n = charsOf(s, &s.lines.items[row].items[col], &buf).len;
    for (0..@max(n, 1)) |skip| if (matchFrom(s, row, col, skip, query)) |end| return end;
    return null;
}

/// `matchEnd` from character `skip` of the cell.
fn matchFrom(s: *const Screen, row_in: usize, col_in: usize, skip: usize, query: []const u21) ?Screen.Pos {
    var row = row_in;
    var col = col_in;
    var end: Screen.Pos = .{ .row = row, .col = @intCast(col) };
    var left = skip; // characters of the next cell not part of the match
    var q: usize = 0;
    while (q < query.len) {
        const cell = while (true) {
            const cells = s.lines.items[row].items;
            if (col < cells.len) {
                if (cells[col].cp != 0) break &cells[col];
                col += 1; // a spacer or a pad
            } else {
                if (!s.isWrapped(row) or row + 1 >= s.lines.items.len) return null;
                row += 1;
                col = 0;
            }
        };
        var buf: [Screen.max_marks + 1]u21 = undefined;
        for (charsOf(s, cell, &buf)[left..]) |cp| {
            if (q == query.len) break;
            if (fold(cp) != fold(query[q])) return null;
            q += 1;
        }
        left = 0;
        col += if (cell.attrs.wide) 2 else 1;
        end = .{ .row = row, .col = @intCast(col) };
    }
    return end;
}

test "scan: all the text, the matches around a place" {
    const t = std.testing;
    var s = Screen.init(t.allocator);
    defer s.deinit();
    s.resize(4, 2); // "xxab" "ABy" wraps; matches over the edge too
    s.feed("ab\r\nxxaABy\r\nno\r\nAb");
    const q = [_]u21{ 'a', 'b' };
    const end = scan(&s, &q, null);
    try t.expectEqual(@as(usize, 3), end.total);
    try t.expectEqual(Screen.TextPos{ .line = 3, .col = 0 }, end.prev.?);
    try t.expectEqual(Screen.TextPos{ .line = 0, .col = 0 }, end.first.?);
    const mid = scan(&s, &q, .{ .line = 1, .col = 3 });
    try t.expect(mid.here);
    try t.expectEqual(@as(usize, 1), mid.before);
    try t.expectEqual(Screen.TextPos{ .line = 0, .col = 0 }, mid.prev.?);
    try t.expectEqual(Screen.TextPos{ .line = 3, .col = 0 }, mid.next.?);
    // It runs over the wrap: from row 1's last cell to row 2's first.
    try t.expectEqual(Screen.Pos{ .row = 2, .col = 1 }, matchEnd(&s, 1, 3, &q).?);
    try t.expectEqual(@as(usize, 0), scan(&s, q[0..1], null).total);
}

test "find marks every match, any case" {
    const t = std.testing;
    const text = [_]u21{ 'a', 'B', 'c', ' ', 'A', 'b', 'C', 'a', 'b' };
    var hit: [text.len]bool = undefined;
    const q = [_]u21{ 'a', 'b' };
    try t.expectEqual(@as(usize, 3), mark(&text, &q, &hit));
    try t.expectEqualSlices(bool, &.{ true, true, false, false, true, true, false, true, true }, &hit);
    // One letter: nothing yet.
    try t.expectEqual(@as(usize, 0), mark(&text, q[0..1], &hit));
    try t.expect(std.mem.indexOfScalar(bool, &hit, true) == null);
    // Overlapping matches.
    const aaa = [_]u21{ 'a', 'a', 'a' };
    var h3: [3]bool = undefined;
    try t.expectEqual(@as(usize, 2), mark(&aaa, &.{ 'A', 'A' }, &h3));
    try t.expectEqualSlices(bool, &.{ true, true, true }, &h3);
    try t.expectEqual(@as(u21, 0xe9), fold(0xc9)); // É → é
    try t.expectEqual(@as(u21, 0x431), fold(0x411)); // Б → б
}

test "a character of several in one cell (mode 2027)" {
    const t = std.testing;
    var s = Screen.init(t.allocator);
    defer s.deinit();
    s.resize(20, 2);
    s.feed("\x1b[?2027ha👍🏽b 🇮🇱");
    var cols: [20]bool = undefined;
    // The emoji with its skin tone, as typed; its second character and on.
    for ([_][]const u21{ &.{ 0x1f44d, 0x1f3fd }, &.{ 0x1f3fd, 'b' }, &.{ 'a', 0x1f44d }, &.{ 0x1f1ee, 0x1f1f1 } }, [_][2]usize{ .{ 1, 3 }, .{ 1, 4 }, .{ 0, 3 }, .{ 5, 7 } }) |q, want| {
        try t.expectEqual(@as(usize, 1), rowHits(&s, 0, q, &cols));
        for (cols, 0..) |on, i| try t.expectEqual(i >= want[0] and i < want[1], on);
        const found = scan(&s, q, null);
        try t.expectEqual(@as(usize, 1), found.total);
        try t.expectEqual(@as(u32, @intCast(want[0])), found.first.?.col);
        try t.expectEqual(@as(u16, @intCast(want[1])), matchEnd(&s, 0, want[0], q).?.col);
    }
    try t.expectEqual(@as(usize, 0), scan(&s, &.{ 0x1f44d, 'b' }, null).total);
}
