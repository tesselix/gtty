// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

//! Which characters make one character on the screen (a grapheme cluster:
//! a family emoji, a flag, a letter with its vowel signs), by Unicode's
//! rules (UAX #29, extended clusters), and how many cells it takes. For
//! programs that turn on mode 2027 (Screen.clusters); everything else
//! counts each character on its own (wcwidth.zig).
//!
//! The table is grapheme_table.zig, Unicode 16.0.0 as wcwidth.zig.

const std = @import("std");
const wcwidth = @import("wcwidth.zig");
const ranges = @import("grapheme_table.zig").ranges;

/// What the rules look at: Unicode's Grapheme_Cluster_Break, with emoji
/// (`pictographic`) and what Indic conjuncts need (`consonant`, `linker`,
/// `extend_conjunct`) as classes of their own.
pub const Class = enum {
    other,
    cr,
    lf,
    control,
    /// Accents, emoji skin tones, U+FE0F, tags, …
    extend,
    extend_conjunct,
    linker,
    zwj,
    regional,
    prepend,
    spacing,
    /// Hangul parts and syllables.
    l,
    v,
    t,
    lv,
    lvt,
    consonant,
    pictographic,

    fn extends(c: Class) bool {
        return c == .extend or c == .extend_conjunct or c == .linker;
    }
};

pub fn classOf(cp: u21) Class {
    if (cp >= 0x20 and cp < 0x7f) return .other;
    if (cp >= 0xac00 and cp <= 0xd7a3) return if ((cp - 0xac00) % 28 == 0) .lv else .lvt;
    var lo: usize = 0;
    var hi: usize = ranges.len;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        const r = ranges[mid];
        if (cp < r[0]) hi = mid else if (cp > r[1]) lo = mid + 1 else return r[2];
    }
    return .other;
}

/// The cluster so far: enough of it to tell whether the next character is
/// part of it, so it can come one character at a time.
pub const State = struct {
    prev: Class,
    /// Emoji, then only accents, then maybe a ZWJ (GB11): an emoji after
    /// the ZWJ belongs to it.
    emoji: bool,
    /// An Indic consonant, then only marks, and a linker among them (GB9c).
    conjunct: enum { none, consonant, linked },
    /// An odd number of regional indicators so far (GB12): half a flag.
    half_flag: bool,

    pub fn init(cp: u21) State {
        const c = classOf(cp);
        return .{
            .prev = c,
            .emoji = c == .pictographic,
            .conjunct = if (c == .consonant) .consonant else .none,
            .half_flag = c == .regional,
        };
    }

    /// Is `cp` part of the cluster? Yes: it is added. No: the state is as
    /// it was (the next cluster starts with `init(cp)`).
    pub fn add(s: *State, cp: u21) bool {
        const c = classOf(cp);
        const joins = switch (s.prev) {
            .cr => c == .lf, // GB3
            .lf, .control => false, // GB4
            else => switch (c) {
                .cr, .lf, .control => false, // GB5
                .extend, .extend_conjunct, .linker, .zwj, .spacing => true, // GB9, GB9a
                .l => s.prev == .l or s.prev == .prepend, // GB6
                .v => s.prev == .l or s.prev == .lv or s.prev == .v or s.prev == .prepend, // GB6, GB7
                .t => s.prev == .lv or s.prev == .lvt or s.prev == .v or s.prev == .t or s.prev == .prepend, // GB7, GB8
                .lv, .lvt => s.prev == .l or s.prev == .prepend, // GB6
                .consonant => s.prev == .prepend or s.conjunct == .linked, // GB9c
                .pictographic => s.prev == .prepend or (s.prev == .zwj and s.emoji), // GB11
                .regional => s.prev == .prepend or s.half_flag, // GB12
                .other, .prepend => s.prev == .prepend, // GB9b
            },
        };
        if (!joins) return false;
        s.emoji = c == .pictographic or (s.emoji and s.prev != .zwj and (c.extends() or c == .zwj));
        s.conjunct = switch (c) {
            .consonant => .consonant,
            .linker => if (s.conjunct == .none) .none else .linked,
            .extend_conjunct, .zwj => s.conjunct,
            else => .none,
        };
        s.half_flag = c == .regional and !s.half_flag;
        s.prev = c;
        return true;
    }
};

/// Cells a cluster starts with: those of its first character. Half a flag
/// takes a whole one's two.
pub fn firstWidth(cp: u21) u2 {
    return if (classOf(cp) == .regional) 2 else wcwidth.width(cp);
}

/// `cp` joining the one-cell cluster that starts with `first` and ends
/// with `prev` makes it two cells wide.
///
/// - U+FE0F after a character that can be an emoji (❤️, 1️⃣).
/// - A vowel sign with a width of its own (कि), and the marks of
///   half-width kana (ｶﾞ). The mode's text doesn't ask for this; Neovim
///   counts them so (not after ASCII), and they need the room.
///
/// - A skin tone after an emoji from U+1F000 on that is narrow by itself
///   (🕵🏾): an emoji for sure then. Not after the older ☝ ✌ ✍ ⛹: they keep
///   their one cell, as Neovim counts them.
pub fn widens(first: u21, prev: u21, cp: u21) bool {
    if (cp == 0xfe0f) return switch (prev) {
        '0'...'9', '#', '*' => true,
        else => classOf(prev) == .pictographic,
    };
    if (cp >= 0x1f3fb and cp <= 0x1f3ff) return prev >= 0x1f000 and classOf(prev) == .pictographic;
    if (first < 0x80) return false;
    return cp == 0xff9e or cp == 0xff9f or classOf(cp) == .spacing;
}

/// The Hangul syllable that `cp` and the parts after it make (ᄒ ᅡ ᆫ: 한), and
/// how many of `marks` it took; null: not such parts, or old ones that have
/// no syllable of their own.
pub fn syllable(cp: u21, marks: []const u21) ?struct { cp: u21, used: usize } {
    var s = cp;
    var used: usize = 0;
    if (cp >= 0x1100 and cp <= 0x1112) {
        if (marks.len == 0 or marks[0] < 0x1161 or marks[0] > 0x1175) return null;
        s = 0xac00 + ((cp - 0x1100) * 21 + (marks[0] - 0x1161)) * 28;
        used = 1;
    } else if (classOf(cp) != .lv) return null;
    if (marks.len > used and marks[used] >= 0x11a8 and marks[used] <= 0x11c2) {
        s += marks[used] - 0x11a7;
        used += 1;
    }
    return if (used == 0) null else .{ .cp = s, .used = used };
}

test "Hangul parts as a syllable" {
    const t = std.testing;
    try t.expectEqual(0xd55c, syllable(0x1112, &.{ 0x1161, 0x11ab }).?.cp); // 한
    try t.expectEqual(0xd558, syllable(0x1112, &.{0x1161}).?.cp); // 하
    try t.expectEqual(0xd55c, syllable(0xd558, &.{0x11ab}).?.cp);
    try t.expectEqual(1, syllable(0xd558, &.{ 0x11ab, 0x301 }).?.used);
    try t.expectEqual(null, syllable(0xd55c, &.{0x11ab}));
    try t.expectEqual(null, syllable(0x1100, &.{0x1100}));
    try t.expectEqual(null, syllable('a', &.{0x301}));
}

/// Cells of one whole cluster (tests).
fn widthOf(cps: []const u21) u2 {
    var w = firstWidth(cps[0]);
    for (cps[1..], cps[0 .. cps.len - 1]) |cp, prev| {
        if (w == 1 and widens(cps[0], prev, cp)) w = 2;
    }
    return w;
}

test "Unicode's GraphemeBreakTest" {
    const t = std.testing;
    var lines = std.mem.tokenizeScalar(u8, @embedFile("grapheme_test.txt"), '\n');
    var n: usize = 0;
    while (lines.next()) |ln| {
        if (ln[0] == '#') continue;
        n += 1;
        var st: ?State = null;
        var breaks = false; // a "/" since the last character
        var words = std.mem.tokenizeScalar(u8, ln, ' ');
        while (words.next()) |word| {
            if (word[0] == '/') {
                breaks = true;
                continue;
            }
            const cp = try std.fmt.parseInt(u21, word, 16);
            if (st) |*s| {
                const before = s.*;
                const joined = s.add(cp);
                if (joined == breaks) {
                    std.debug.print("{s}: at {s}, joined {}\n", .{ ln, word, joined });
                    return error.WrongBreak;
                }
                if (!joined) try t.expectEqual(before, s.*);
                if (!joined) s.* = .init(cp);
            } else st = .init(cp);
            breaks = false;
        }
    }
    try t.expectEqual(@as(usize, 1093), n);
}

test "the table is sorted" {
    for (ranges[1..], ranges[0 .. ranges.len - 1]) |r, before| try std.testing.expect(r[0] > before[1] and r[0] <= r[1]);
}

test "cluster widths" {
    const t = std.testing;
    try t.expectEqual(2, widthOf(&.{ 0x1f468, 0x200d, 0x1f469, 0x200d, 0x1f467 }));
    try t.expectEqual(2, widthOf(&.{ 0x1f44d, 0x1f3fd }));
    try t.expectEqual(2, widthOf(&.{ 0x1f1ee, 0x1f1f1 })); // 🇮🇱
    try t.expectEqual(2, widthOf(&.{0x1f1ee}));
    try t.expectEqual(1, widthOf(&.{0x2764}));
    try t.expectEqual(2, widthOf(&.{ 0x2764, 0xfe0f }));
    try t.expectEqual(1, widthOf(&.{ 0x2764, 0xfe0e }));
    try t.expectEqual(2, widthOf(&.{ '1', 0xfe0f, 0x20e3 }));
    try t.expectEqual(1, widthOf(&.{ 'a', 0xfe0f }));
    try t.expectEqual(2, widthOf(&.{ 0x1f575, 0x1f3fe })); // 🕵🏾
    try t.expectEqual(1, widthOf(&.{ 0x261d, 0x1f3fe })); // ☝🏾
    try t.expectEqual(2, widthOf(&.{ 0x915, 0x93f })); // कि
    try t.expectEqual(1, widthOf(&.{ 0x915, 0x94d, 0x937 })); // क्ष
    try t.expectEqual(1, widthOf(&.{ 'a', 0x93f }));
    try t.expectEqual(2, widthOf(&.{ 0x1112, 0x1161, 0x11ab })); // Hangul parts
    try t.expectEqual(1, widthOf(&.{ 0x5e9, 0x5c1, 0x5b8 })); // שָׁ
}
