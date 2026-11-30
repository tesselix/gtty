// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

//! Pasting a file's path after `cd ` / `pushd `: the shell can't cd into
//! a file, so gtty pastes the folder it is in. Pure text work; the file
//! system check is the caller's (`isFile`).

const std = @import("std");

/// The typed line up to the cursor is a folder command waiting for its
/// argument: `cd ` or `pushd ` (leading blanks and several blanks after
/// it allowed), nothing else.
pub fn wantsFolder(typed: []const u8) bool {
    const t = std.mem.trimStart(u8, typed, " \t");
    for ([_][]const u8{ "cd", "pushd" }) |cmd| {
        if (!std.mem.startsWith(u8, t, cmd)) continue;
        const rest = t[cmd.len..];
        if (rest.len > 0 and std.mem.trim(u8, rest, " \t").len == 0) return true;
    }
    return false;
}

/// The pasted text when it is one path with a folder part (a `/` in it,
/// not at its end): the text trimmed, else null. A bare name stays as it
/// is (where it lives isn't known).
pub fn pathOf(text: []const u8) ?[]const u8 {
    const t = std.mem.trim(u8, text, " \t\r\n");
    if (t.len < 2 or std.mem.indexOfAny(u8, t, "\r\n") != null) return null;
    const slash = std.mem.lastIndexOfScalar(u8, t, '/') orelse return null;
    if (slash == t.len - 1) return null;
    return t;
}

/// `path`'s folder part, in the form it was written (`~/a/b.txt` →
/// `~/a`, `src/x.c` → `src`, `/etc/hosts` → `/`).
pub fn folderOf(path: []const u8) []const u8 {
    const slash = std.mem.lastIndexOfScalar(u8, path, '/') orelse return path;
    return if (slash == 0) "/" else path[0..slash];
}

/// `dir` for the shell, as the typed line takes it: quoted when it needs
/// it, a leading `~/` kept outside the quotes so it still expands.
pub fn writeArg(out: *std.Io.Writer, dir: []const u8) !void {
    var rest = dir;
    if (std.mem.eql(u8, dir, "~") or std.mem.startsWith(u8, dir, "~/")) {
        try out.writeAll(dir[0..@min(2, dir.len)]);
        rest = dir[@min(2, dir.len)..];
    }
    const plain = for (rest) |ch| {
        if (!std.ascii.isAlphanumeric(ch) and std.mem.indexOfScalar(u8, "._-/+:@,%=~", ch) == null and ch < 0x80) break false;
    } else true;
    if (plain) return out.writeAll(rest);
    try out.writeByte('\'');
    for (rest) |ch| {
        if (ch == '\'') try out.writeAll("'\\''") else try out.writeByte(ch);
    }
    try out.writeByte('\'');
}

test "wantsFolder" {
    try std.testing.expect(wantsFolder("cd "));
    try std.testing.expect(wantsFolder("  pushd  "));
    try std.testing.expect(!wantsFolder("cd"));
    try std.testing.expect(!wantsFolder("cd foo "));
    try std.testing.expect(!wantsFolder("cdx "));
    try std.testing.expect(!wantsFolder("vim "));
    try std.testing.expect(!wantsFolder(""));
}

test "pathOf" {
    try std.testing.expectEqualStrings("/a/b.txt", pathOf(" /a/b.txt\n").?);
    try std.testing.expectEqualStrings("~/x/y", pathOf("~/x/y").?);
    try std.testing.expect(pathOf("notes.txt") == null);
    try std.testing.expect(pathOf("/a/b/") == null);
    try std.testing.expect(pathOf("/a/b\n/c/d") == null);
}

test "folderOf" {
    try std.testing.expectEqualStrings("~/a", folderOf("~/a/b.txt"));
    try std.testing.expectEqualStrings("src", folderOf("src/x.c"));
    try std.testing.expectEqualStrings("/", folderOf("/hosts"));
}

test "writeArg" {
    var buf: [128]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buf);
    try writeArg(&out, "~/My Files/it's");
    try std.testing.expectEqualStrings("~/'My Files/it'\\''s'", out.buffered());
    out = .fixed(&buf);
    try writeArg(&out, "/usr/local");
    try std.testing.expectEqualStrings("/usr/local", out.buffered());
}
