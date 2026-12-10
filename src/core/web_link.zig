// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

//! Web addresses in a line of output: which characters around a column
//! are one (`https://…`, `http://localhost:3000`). Pure text work; the job
//! window outlines it (JobWindow.webHover) and App opens or copies it.

const std = @import("std");

/// The longest address taken.
pub const max = 2048;

const schemes = [_][]const u8{ "https://", "http://" };

/// An address gtty opens: http or https, one line of printable ASCII or
/// UTF-8, nothing else (a program can put any text in a link: never a
/// `file:` or an app's own scheme).
pub fn isWeb(url: []const u8) bool {
    if (url.len > max) return false;
    for (url) |ch| if (ch <= 0x20 or ch == 0x7f) return false;
    if (!std.unicode.utf8ValidateSlice(url)) return false;
    for (schemes) |s| if (url.len > s.len and std.ascii.startsWithIgnoreCase(url, s)) return true;
    return false;
}

/// A character that can be in an address. 0 is a wide character's spacer.
/// Not: blanks, quotes, brackets that set an address apart (`<…>`), the
/// lines of a table, full-width punctuation.
fn inUrl(cp: u21) bool {
    return switch (cp) {
        0 => true,
        1...0x20, 0x7f...0xa0 => false,
        '"', '<', '>', '`', '{', '}', '|', '\\', '^' => false,
        0x2000...0x206f, 0x2500...0x259f, 0x3000...0x303f, 0xff00...0xff0f, 0xff1a...0xff20, 0xff3b...0xff40, 0xff5b...0xff65 => false,
        else => true,
    };
}

fn schemeAt(line: []const u21, i: usize) ?usize {
    next: for (schemes) |s| {
        if (i + s.len > line.len) continue;
        for (s, line[i..][0..s.len]) |a, b| if (b > 0x7f or a != std.ascii.toLower(@intCast(b))) continue :next;
        return s.len;
    }
    return null;
}

/// The address around column `col` of `line`: its columns [start, end).
pub fn around(line: []const u21, col: usize) ?[2]usize {
    if (col >= line.len or !inUrl(line[col])) return null;
    // The start: the nearest scheme at or left of the column in the same
    // run (the column may be in the scheme itself).
    var run = col;
    while (run > 0 and inUrl(line[run - 1]) and col - run < max) run -= 1;
    var start: ?usize = null;
    var i = run;
    while (i <= col) : (i += 1) if (schemeAt(line, i) != null) {
        start = i;
    };
    const a = start orelse return null;
    const body = a + schemeAt(line, a).?;
    var end = body;
    while (end < line.len and inUrl(line[end]) and end - a < max) end += 1;
    // Another address right after it, with nothing between (`a,https://b`).
    i = body;
    while (i < end) : (i += 1) if (schemeAt(line, i) != null and line[i - 1] != '/' and line[i - 1] != '=') {
        end = i;
    };
    end = trimEnd(line, body, end);
    if (end <= body or col >= end) return null;
    return .{ a, end };
}

/// Punctuation after an address isn't part of it: `.` `,` …, and a closing
/// bracket that has no opening one in it (`(see https://x.io/a_(b))`).
fn trimEnd(line: []const u21, from: usize, end_in: usize) usize {
    var end = end_in;
    while (end > from) : (end -= 1) switch (line[end - 1]) {
        '.', ',', ':', ';', '!', '?', '\'', '*', 0x2026 => {},
        ')' => if (count(line[from..end], '(') >= count(line[from..end], ')')) break,
        ']' => if (count(line[from..end], '[') >= count(line[from..end], ']')) break,
        else => break,
    };
    return end;
}

fn count(s: []const u21, cp: u21) usize {
    return std.mem.count(u21, s, &.{cp});
}

/// The address in `span` (a part of a line `around` gave) as UTF-8.
pub fn write(span: []const u21, buf: []u8) ?[]const u8 {
    var n: usize = 0;
    for (span) |cp| {
        if (cp == 0) continue;
        const len = std.unicode.utf8CodepointSequenceLength(cp) catch return null;
        if (n + len > buf.len) return null;
        n += std.unicode.utf8Encode(cp, buf[n..]) catch return null;
    }
    return if (isWeb(buf[0..n])) buf[0..n] else null;
}

fn find(text: []const u8, col: usize, buf: []u8) ?[]const u8 {
    var line: [256]u21 = undefined;
    var n: usize = 0;
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    while (it.nextCodepoint()) |cp| : (n += 1) line[n] = cp;
    const r = around(line[0..n], col) orelse return null;
    return write(line[r[0]..r[1]], buf);
}

test "the address around a column" {
    const t = std.testing;
    var b: [256]u8 = undefined;
    const doc = "see https://x.io/a?b=c&d=1#e, or (http://localhost:3000/).";
    try t.expectEqualStrings("https://x.io/a?b=c&d=1#e", find(doc, 4, &b).?);
    try t.expectEqualStrings("https://x.io/a?b=c&d=1#e", find(doc, 27, &b).?);
    try t.expect(find(doc, 28, &b) == null); // the comma
    try t.expect(find(doc, 1, &b) == null);
    try t.expectEqualStrings("http://localhost:3000/", find(doc, 40, &b).?);
    try t.expectEqualStrings("https://x.io/a_(b)", find("(https://x.io/a_(b))", 5, &b).?);
    try t.expectEqualStrings("https://x.io", find("url='https://x.io'", 8, &b).?);
    try t.expectEqualStrings("https://b.io", find("https://a.io,https://b.io", 15, &b).?);
    try t.expectEqualStrings("https://a.io", find("https://a.io,https://b.io", 2, &b).?);
    // An address inside another one (a redirect) stays whole from the left.
    try t.expectEqualStrings("https://a.io/?u=https://b.io/x", find("https://a.io/?u=https://b.io/x", 2, &b).?);
    try t.expectEqualStrings("HTTPS://X.io", find("HTTPS://X.io", 0, &b).?);
    try t.expectEqualStrings("https://x.io/é", find("│https://x.io/é│", 3, &b).?);
    try t.expect(find("https://", 2, &b) == null);
    try t.expect(find("ssh://host/x", 2, &b) == null);
}

test "only web addresses" {
    const t = std.testing;
    try t.expect(isWeb("https://x.io"));
    try t.expect(!isWeb("file:///etc/passwd"));
    try t.expect(!isWeb("javascript:alert(1)"));
    try t.expect(!isWeb("https://x.io/a b"));
    try t.expect(!isWeb("https://x.io/\x07"));
    try t.expect(!isWeb("https://"));
}
