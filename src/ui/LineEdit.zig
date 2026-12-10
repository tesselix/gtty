// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

//! A one-line text field's editing (a modal's input: renaming a file):
//! the text, the cursor and a selection (`anchor` … `cursor`). The usual
//! keys: ←/→ (by words with ⌥ / Ctrl), Home / End (⌘ + ←/→), Shift
//! extends the selection, Backspace / Delete (by words with ⌥ / Ctrl),
//! typing or pasting replaces the selection. Pure: no drawing, no keys
//! (Modal maps the keys).
//!
//! Also where typed text stands, for every field and the prompt (`Flow`,
//! `spotOf`, `posAt`, `scrollStart`): a wide character (漢 😀) takes two
//! cells, a zero-width one (an accent) none: it belongs to the character
//! before it, and the two are one step for ← / →, Backspace and Delete.

const std = @import("std");
const wcwidth = @import("../core/wcwidth.zig");

const LineEdit = @This();

pub const max = 4095;

// ------------------------------------------------------------ placing text

/// The position after the character at `i` and its zero-width followers.
pub fn nextPos(s: []const u21, i: usize) usize {
    if (i >= s.len) return s.len;
    var k = i + 1;
    while (k < s.len and wcwidth.width(s[k]) == 0) k += 1;
    return k;
}

/// The position before the character (with its zero-width followers) that
/// ends at `i`.
pub fn prevPos(s: []const u21, i: usize) usize {
    var k = @min(i, s.len) -| 1;
    while (k > 0 and wcwidth.width(s[k]) == 0) k -= 1;
    return k;
}

/// The same in UTF-8: where the last character of `s` starts.
pub fn lastChar(s: []const u8) usize {
    var i = s.len;
    while (i > 0) {
        i -= 1;
        while (i > 0 and s[i] & 0xc0 == 0x80) i -= 1;
        const cp = std.unicode.utf8Decode(s[i..][0..@min(std.unicode.utf8ByteSequenceLength(s[i]) catch 1, s.len - i)]) catch break;
        if (wcwidth.width(cp) != 0) break;
    }
    return i;
}

/// The cells `s` takes on one row.
pub fn cellsOf(s: []const u21) usize {
    var n: usize = 0;
    for (s) |cp| n += wcwidth.width(cp);
    return n;
}

/// `widths` of a field whose text runs on past its edge.
pub const one_row = [1]usize{std.math.maxInt(usize) / 2};

pub const Spot = struct { row: usize, col: usize };

/// Places text from `i` on in rows of `widths` cells: each character's row
/// and column. A wide one that doesn't fit at a row's end goes to the next
/// row; `next` gives null at the end of the text or of the last row.
pub const Flow = struct {
    s: []const u21,
    i: usize,
    widths: []const usize,
    row: usize = 0,
    col: usize = 0,

    /// The character s[at], its zero-width followers s[at + 1 .. end].
    pub const Item = struct { at: usize, end: usize, row: usize, col: usize, cells: u2 };

    pub fn next(f: *Flow) ?Item {
        if (f.i >= f.s.len) return null;
        const cells = wcwidth.width(f.s[f.i]);
        // (A row too narrow for a wide character takes it anyway.)
        while (f.row < f.widths.len and f.col > 0 and f.col + cells > f.widths[f.row]) {
            if (f.row + 1 == f.widths.len) return null;
            f.row += 1;
            f.col = 0;
        }
        const it: Item = .{ .at = f.i, .end = nextPos(f.s, f.i), .row = f.row, .col = f.col, .cells = cells };
        f.i = it.end;
        f.col += cells;
        return it;
    }
};

/// Where the cursor at `pos` stands when the text is shown from `start`
/// on; null: out of view. After the last character of a full row: at the
/// start of the next one.
pub fn spotOf(s: []const u21, start: usize, widths: []const usize, pos: usize) ?Spot {
    if (pos < start) return null;
    var f: Flow = .{ .s = s, .i = start, .widths = widths };
    while (f.i < s.len and f.i <= pos) {
        const it = f.next() orelse break;
        if (pos < it.end) return .{ .row = it.row, .col = it.col };
    }
    if (f.i < pos) return null;
    if (f.col < widths[f.row]) return .{ .row = f.row, .col = f.col };
    return if (f.row + 1 < widths.len) .{ .row = f.row + 1, .col = 0 } else null;
}

/// The first character to show so that the cursor is in view: 0 while the
/// text before it fits.
pub fn scrollStart(s: []const u21, widths: []const usize, cursor: usize) usize {
    var cap: usize = 0;
    for (widths) |w| cap += w;
    // Back from the cursor as far as the cells could reach, then on until
    // it fits (a row's last cell can stay empty before a wide character).
    var start = cursor;
    var cells: usize = 1;
    while (start > 0) {
        const p = prevPos(s, start);
        cells += cellsOf(s[p..start]);
        if (cells > cap) break;
        start = p;
    }
    while (start < cursor and spotOf(s, start, widths, cursor) == null) start = nextPos(s, start);
    return start;
}

/// The position nearest to column `col` (in cells, with a fraction) of
/// `row`: a character's left half is before it, its right half after it.
pub fn posAt(s: []const u21, start: usize, widths: []const usize, row: usize, col: f32) usize {
    var f: Flow = .{ .s = s, .i = start, .widths = widths };
    var pos = @min(start, s.len);
    while (f.next()) |it| {
        if (it.row > row) break;
        if (it.row == row and col < @as(f32, @floatFromInt(it.col)) + @as(f32, @floatFromInt(it.cells)) / 2) return it.at;
        pos = it.end;
    }
    return pos;
}

// ------------------------------------------------------------ the field

buf: [max]u21 = undefined,
len: usize = 0,
cursor: usize = 0,
/// The other end of the selection (== cursor: none).
anchor: usize = 0,

pub fn init(s: []const u8) LineEdit {
    var e: LineEdit = .{};
    e.insert(s);
    return e;
}

pub fn chars(e: *const LineEdit) []const u21 {
    return e.buf[0..e.len];
}

/// The text as UTF-8 in `out`.
pub fn text(e: *const LineEdit, out: []u8) []const u8 {
    var n: usize = 0;
    for (e.chars()) |cp| {
        var tmp: [4]u8 = undefined;
        const k = std.unicode.utf8Encode(cp, &tmp) catch continue;
        if (n + k > out.len) break;
        @memcpy(out[n..][0..k], tmp[0..k]);
        n += k;
    }
    return out[0..n];
}

/// The selected text as UTF-8 in `out` (empty: none).
pub fn selectedText(e: *const LineEdit, out: []u8) []const u8 {
    const s = e.selection();
    var part = e.*;
    @memcpy(part.buf[0 .. s[1] - s[0]], e.buf[s[0]..s[1]]);
    part.len = s[1] - s[0];
    return part.text(out);
}

/// The selection [lo, hi) (lo == hi: none).
pub fn selection(e: *const LineEdit) [2]usize {
    return .{ @min(e.anchor, e.cursor), @max(e.anchor, e.cursor) };
}

/// Select [lo, hi), the cursor at its end.
pub fn select(e: *LineEdit, lo: usize, hi: usize) void {
    e.anchor = @min(lo, e.len);
    e.cursor = @min(hi, e.len);
}

/// A file name being renamed: select the name up to its last dot (all of
/// it when there is none, or only a leading one: ".profile").
pub fn selectStem(e: *LineEdit) void {
    var dot: ?usize = null;
    for (e.chars(), 0..) |cp, i| if (cp == '.' and i > 0) {
        dot = i;
    };
    e.select(0, dot orelse e.len);
}

fn deleteSel(e: *LineEdit) bool {
    const s = e.selection();
    if (s[0] == s[1]) return false;
    std.mem.copyForwards(u21, e.buf[s[0] .. e.len - (s[1] - s[0])], e.buf[s[1]..e.len]);
    e.len -= s[1] - s[0];
    e.cursor = s[0];
    e.anchor = s[0];
    return true;
}

/// Typed or pasted text (line ends and control characters dropped)
/// replaces the selection.
pub fn insert(e: *LineEdit, s: []const u8) void {
    _ = e.deleteSel();
    var it = (std.unicode.Utf8View.init(s) catch return).iterator();
    while (it.nextCodepoint()) |cp| {
        if (cp < 0x20 or cp == 0x7f or e.len == max) continue;
        std.mem.copyBackwards(u21, e.buf[e.cursor + 1 .. e.len + 1], e.buf[e.cursor..e.len]);
        e.buf[e.cursor] = cp;
        e.len += 1;
        e.cursor += 1;
    }
    e.anchor = e.cursor;
}

fn isWord(cp: u21) bool {
    return switch (cp) {
        ' ', '.', '-', '_', '/', '(', ')', '[', ']', ',' => false,
        else => true,
    };
}

fn wordLeftOf(e: *const LineEdit, from: usize) usize {
    var i = from;
    while (i > 0 and !isWord(e.buf[i - 1])) i -= 1;
    while (i > 0 and isWord(e.buf[i - 1])) i -= 1;
    return i;
}

fn wordRightOf(e: *const LineEdit, from: usize) usize {
    var i = from;
    while (i < e.len and !isWord(e.buf[i])) i += 1;
    while (i < e.len and isWord(e.buf[i])) i += 1;
    return i;
}

pub const Move = enum { left, right, word_left, word_right, home, end };

/// Move the cursor; `extend` (Shift) keeps the selection's other end,
/// else a plain ←/→ on a selection goes to its edge.
pub fn move(e: *LineEdit, m: Move, extend: bool) void {
    const s = e.selection();
    const to: usize = switch (m) {
        .left => if (!extend and s[0] != s[1]) s[0] else prevPos(e.chars(), e.cursor),
        .right => if (!extend and s[0] != s[1]) s[1] else nextPos(e.chars(), e.cursor),
        .word_left => e.wordLeftOf(e.cursor),
        .word_right => e.wordRightOf(e.cursor),
        .home => 0,
        .end => e.len,
    };
    e.cursor = to;
    if (!extend) e.anchor = to;
}

/// Backspace (`word`: the word before the cursor): the selection, else
/// what is before the cursor.
pub fn backspace(e: *LineEdit, word: bool) void {
    if (e.deleteSel()) return;
    e.anchor = if (word) e.wordLeftOf(e.cursor) else prevPos(e.chars(), e.cursor);
    _ = e.deleteSel();
}

/// Delete (`word`: the word after the cursor): the selection, else what
/// is after the cursor.
pub fn delete(e: *LineEdit, word: bool) void {
    if (e.deleteSel()) return;
    e.anchor = if (word) e.wordRightOf(e.cursor) else nextPos(e.chars(), e.cursor);
    _ = e.deleteSel();
}

/// The word (or run of other characters) around position `i`.
pub fn wordAt(e: *const LineEdit, i: usize) [2]usize {
    if (e.len == 0) return .{ 0, 0 };
    const at = @min(i, e.len - 1);
    const kind = isWord(e.buf[at]);
    var lo = at;
    while (lo > 0 and isWord(e.buf[lo - 1]) == kind) lo -= 1;
    var hi = at + 1;
    while (hi < e.len and isWord(e.buf[hi]) == kind) hi += 1;
    return .{ lo, hi };
}

pub fn selectAll(e: *LineEdit) void {
    e.select(0, e.len);
}

test "line editing" {
    const t = std.testing;
    var buf: [300]u8 = undefined;
    var e = LineEdit.init("My File.txt");
    e.selectStem();
    try t.expectEqual([2]usize{ 0, 7 }, e.selection());
    e.insert("Report");
    try t.expectEqualStrings("Report.txt", e.text(&buf));
    e.move(.end, false);
    e.backspace(true);
    try t.expectEqualStrings("Report.", e.text(&buf));
    e.move(.word_left, false);
    try t.expectEqual(@as(usize, 0), e.cursor);
    e.move(.word_right, true);
    try t.expectEqual([2]usize{ 0, 6 }, e.selection());
    e.delete(false);
    try t.expectEqualStrings(".", e.text(&buf));

    var d = LineEdit.init(".profile");
    d.selectStem();
    try t.expectEqual([2]usize{ 0, 8 }, d.selection());
    var a = LineEdit.init("archive.tar.gz");
    a.selectStem();
    try t.expectEqual([2]usize{ 0, 11 }, a.selection());
    a.move(.left, false);
    try t.expectEqual(@as(usize, 0), a.cursor);
    a.insert("x\ny");
    try t.expectEqualStrings("xyarchive.tar.gz", a.text(&buf));
}

test "placing text: wide and zero-width characters" {
    const t = std.testing;
    // a 😀 漢 e+◌́ ' ' b: columns 0, 1, 3, 5, 6, 7.
    const s = [_]u21{ 'a', 0x1f600, 0x6f22, 'e', 0x301, ' ', 'b' };
    const cols = [_]usize{ 0, 1, 3, 5, 5, 6, 7, 8 };
    for (cols, 0..) |col, i| try t.expectEqual(Spot{ .row = 0, .col = col }, spotOf(&s, 0, &.{20}, i).?);
    try t.expectEqual(@as(usize, 8), cellsOf(&s));
    // One step over the accented e, both ways.
    try t.expectEqual(@as(usize, 5), nextPos(&s, 3));
    try t.expectEqual(@as(usize, 3), prevPos(&s, 5));
    // The mouse: an emoji's left half is before it, its right half after.
    try t.expectEqual(@as(usize, 1), posAt(&s, 0, &.{20}, 0, 1.9));
    try t.expectEqual(@as(usize, 2), posAt(&s, 0, &.{20}, 0, 2.1));
    try t.expectEqual(@as(usize, 3), posAt(&s, 0, &.{20}, 0, 5.4));
    try t.expectEqual(@as(usize, 5), posAt(&s, 0, &.{20}, 0, 5.6));
    try t.expectEqual(s.len, posAt(&s, 0, &.{20}, 0, 99));

    // Two rows, 4 and 5 cells: 漢 doesn't fit in the last cell of the first.
    const two = [_]usize{ 4, 5 };
    try t.expectEqual(Spot{ .row = 1, .col = 0 }, spotOf(&s, 0, &two, 2).?);
    try t.expectEqual(Spot{ .row = 1, .col = 2 }, spotOf(&s, 0, &two, 3).?);
    try t.expectEqual(@as(usize, 2), posAt(&s, 0, &two, 0, 9));
    try t.expectEqual(@as(usize, 0), scrollStart(&s, &two, 6));
    // The cursor at the end needs a cell the rows don't have: scrolled.
    try t.expectEqual(@as(?Spot, null), spotOf(&s, 0, &two, 7));
    const st = scrollStart(&s, &two, 7);
    try t.expectEqual(@as(usize, 1), st);
    try t.expect(spotOf(&s, st, &two, 7) != null);
}

test "placing text: plain characters as before" {
    const t = std.testing;
    var s: [64]u21 = undefined;
    @memset(&s, 'x');
    const widths = [_]usize{ 10, 20 };
    for (0..s.len + 1) |cur| {
        const start = scrollStart(&s, &widths, cur);
        try t.expectEqual((cur + 1) -| 30, start);
        const k = cur - start;
        const want: Spot = if (k < 10) .{ .row = 0, .col = k } else .{ .row = 1, .col = k - 10 };
        try t.expectEqual(want, spotOf(&s, start, &widths, cur).?);
    }
    try t.expectEqual(@as(usize, 0), scrollStart(&.{}, &widths, 0));
    try t.expectEqual(Spot{ .row = 0, .col = 0 }, spotOf(&.{}, 0, &widths, 0).?);
    try t.expectEqual(@as(usize, 0), posAt(&.{}, 0, &widths, 1, 5));
    // Rows narrower than a wide character: no hang, the cursor in view.
    const w = [_]u21{ 0x6f22, 0x6f22, 0x6f22 };
    for (0..4) |cur| _ = scrollStart(&w, &.{ 1, 1 }, cur);
}

test "editing: a character and its accents are one" {
    const t = std.testing;
    var buf: [64]u8 = undefined;
    var e = LineEdit.init("ae\u{301}\u{1f600}");
    e.backspace(false);
    try t.expectEqualStrings("ae\u{301}", e.text(&buf));
    e.move(.left, false);
    try t.expectEqual(@as(usize, 1), e.cursor);
    e.move(.right, true);
    try t.expectEqual([2]usize{ 1, 3 }, e.selection());
    e.move(.left, false);
    e.delete(false);
    try t.expectEqualStrings("a", e.text(&buf));
    try t.expectEqual(@as(usize, 1), lastChar("ae\u{301}"));
    try t.expectEqual(@as(usize, 2), lastChar("ab\u{1f600}"));
    try t.expectEqual(@as(usize, 0), lastChar("\u{301}"));
    try t.expectEqual(@as(usize, 0), lastChar(""));
}
