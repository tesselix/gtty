// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

//! The kitty keyboard protocol
//! (https://sw.kovidgoyal.net/kitty/keyboard-protocol/): what a program
//! that asked for it gets for a key (`encode`), and the flags it asked
//! with (`Stack`, one per screen). Pure: no SDL, no window.

const std = @import("std");

/// What the program asked for (`ESC[>5u`, …); none: the old encoding.
pub const Flags = packed struct(u5) {
    /// 1: keys the old encoding mixes up (Esc, Ctrl / Alt + a key) are sequences.
    disambiguate: bool = false,
    /// 2: repeats and releases are told apart from presses.
    events: bool = false,
    /// 4: the key's shifted character and its place on a US keyboard too.
    alternates: bool = false,
    /// 8: every key is a sequence, those that type text and Shift, Ctrl, … too.
    all: bool = false,
    /// 16: with 8, the text the key typed too.
    text: bool = false,

    pub fn any(f: Flags) bool {
        return @as(u5, @bitCast(f)) != 0;
    }

    /// The number in a sequence; bits this version doesn't know are dropped.
    pub fn from(n: u32) Flags {
        return @bitCast(@as(u5, @truncate(n)));
    }
};

/// The flags of one screen: those on now, and the ones pushed under them.
pub const Stack = struct {
    /// More pushes than this: the oldest are forgotten.
    pub const max = 16;

    now: Flags = .{},
    under: [max - 1]Flags = undefined,
    n: usize = 0,

    /// `ESC[><flags>u`
    pub fn push(s: *Stack, f: Flags) void {
        if (s.n == s.under.len) {
            std.mem.copyForwards(Flags, s.under[0 .. s.n - 1], s.under[1..s.n]);
            s.n -= 1;
        }
        s.under[s.n] = s.now;
        s.n += 1;
        s.now = f;
    }

    /// `ESC[<<n>u`; more than there are: all flags off.
    pub fn pop(s: *Stack, n: u32) void {
        if (n == 0) return;
        if (n > s.n) {
            s.* = .{};
            return;
        }
        s.n -= n;
        s.now = s.under[s.n];
    }

    /// `ESC[=<flags>;<mode>u`: 1 exactly these, 2 these too, 3 not these.
    pub fn set(s: *Stack, f: Flags, mode: u32) void {
        const a: u5 = @bitCast(s.now);
        const b: u5 = @bitCast(f);
        s.now = @bitCast(switch (mode) {
            1 => b,
            2 => a | b,
            3 => a & ~b,
            else => return,
        });
    }
};

pub const Mods = packed struct(u8) {
    shift: bool = false,
    alt: bool = false,
    ctrl: bool = false,
    super: bool = false,
    hyper: bool = false,
    meta: bool = false,
    caps: bool = false,
    num: bool = false,

    fn withoutLocks(m: Mods) Mods {
        var x = m;
        x.caps = false;
        x.num = false;
        return x;
    }

    fn none(m: Mods) bool {
        return @as(u8, @bitCast(m)) == 0;
    }
};

pub const Action = enum(u2) { press = 1, repeat = 2, release = 3 };

/// Keys that type no character of their own. From `caps_lock` on these
/// are the protocol's numbers; the ones before it are written with older
/// numbers and endings (`form`).
pub const code = struct {
    pub const escape = 57344;
    pub const enter = 57345;
    pub const tab = 57346;
    pub const backspace = 57347;
    pub const insert = 57348;
    pub const delete = 57349;
    pub const left = 57350;
    pub const right = 57351;
    pub const up = 57352;
    pub const down = 57353;
    pub const page_up = 57354;
    pub const page_down = 57355;
    pub const home = 57356;
    pub const end = 57357;
    pub const caps_lock = 57358;
    pub const scroll_lock = 57359;
    pub const num_lock = 57360;
    pub const print_screen = 57361;
    pub const pause = 57362;
    pub const menu = 57363;
    pub const f1 = 57364; // … f35 = 57398
    pub const kp_0 = 57399; // … kp_9 = 57408
    pub const kp_decimal = 57409;
    pub const kp_divide = 57410;
    pub const kp_multiply = 57411;
    pub const kp_subtract = 57412;
    pub const kp_add = 57413;
    pub const kp_enter = 57414;
    pub const kp_equal = 57415;
    pub const kp_separator = 57416;
    pub const kp_left = 57417;
    pub const kp_right = 57418;
    pub const kp_up = 57419;
    pub const kp_down = 57420;
    pub const kp_page_up = 57421;
    pub const kp_page_down = 57422;
    pub const kp_home = 57423;
    pub const kp_end = 57424;
    pub const kp_insert = 57425;
    pub const kp_delete = 57426;
    pub const kp_begin = 57427;
    pub const media_play = 57428;
    pub const media_pause = 57429;
    pub const media_play_pause = 57430;
    pub const media_stop = 57432;
    pub const media_fast_forward = 57433;
    pub const media_rewind = 57434;
    pub const media_next = 57435;
    pub const media_previous = 57436;
    pub const media_record = 57437;
    pub const volume_down = 57438;
    pub const volume_up = 57439;
    pub const volume_mute = 57440;
    pub const left_shift = 57441;
    pub const left_control = 57442;
    pub const left_alt = 57443;
    pub const left_super = 57444;
    pub const left_hyper = 57445;
    pub const left_meta = 57446;
    pub const right_shift = 57447;
    pub const right_control = 57448;
    pub const right_alt = 57449;
    pub const right_super = 57450;
    pub const right_hyper = 57451;
    pub const right_meta = 57452;
    pub const level3_shift = 57453;
    pub const level5_shift = 57454;
};

pub const Key = struct {
    /// The character the key types without Shift, in the user's layout, or
    /// one of `code`; 0: text that came without a key (an emoji picked).
    code: u21,
    /// What it types with Shift (0: not known).
    shifted: u21 = 0,
    /// The character at its place on a US keyboard (0: none).
    us: u21 = 0,
    mods: Mods = .{},
    action: Action = .press,
    /// What it typed, without control characters; empty for a release.
    text: []const u8 = "",
};

pub const Out = union(enum) {
    /// Nothing to send (a release nobody asked for, Shift alone, …).
    none,
    /// As without the protocol: the flags on don't touch this key.
    legacy,
    bytes: []const u8,
};

/// Does the key type a character (without Ctrl and the like)?
pub fn types(c: u21) bool {
    return switch (c) {
        0 => false,
        57344...57398 => false,
        code.kp_enter => false,
        code.kp_0...code.kp_add, code.kp_equal, code.kp_separator => true,
        code.kp_left...63743 => false,
        else => c >= 0x20 and c != 0x7f,
    };
}

/// Shift, Ctrl, Caps Lock, …: keys that only change others.
pub fn isModifier(c: u21) bool {
    return switch (c) {
        code.caps_lock, code.scroll_lock, code.num_lock => true,
        code.left_shift...code.level5_shift => true,
        else => false,
    };
}

/// The key on the main keyboard a keypad key stands for (flag 1 off).
fn withoutKeypad(c: u21) u21 {
    return switch (c) {
        code.kp_enter => code.enter,
        code.kp_left => code.left,
        code.kp_right => code.right,
        code.kp_up => code.up,
        code.kp_down => code.down,
        code.kp_page_up => code.page_up,
        code.kp_page_down => code.page_down,
        code.kp_home => code.home,
        code.kp_end => code.end,
        code.kp_insert => code.insert,
        code.kp_delete => code.delete,
        else => c,
    };
}

/// How a key is written: `ESC[<num>…<final>`.
fn form(c: u21) struct { num: u21, final: u8 } {
    return switch (c) {
        code.escape => .{ .num = 27, .final = 'u' },
        code.enter => .{ .num = 13, .final = 'u' },
        code.tab => .{ .num = 9, .final = 'u' },
        code.backspace => .{ .num = 127, .final = 'u' },
        code.insert => .{ .num = 2, .final = '~' },
        code.delete => .{ .num = 3, .final = '~' },
        code.left => .{ .num = 1, .final = 'D' },
        code.right => .{ .num = 1, .final = 'C' },
        code.up => .{ .num = 1, .final = 'A' },
        code.down => .{ .num = 1, .final = 'B' },
        code.page_up => .{ .num = 5, .final = '~' },
        code.page_down => .{ .num = 6, .final = '~' },
        code.home => .{ .num = 1, .final = 'H' },
        code.end => .{ .num = 1, .final = 'F' },
        code.kp_begin => .{ .num = 1, .final = 'E' },
        code.f1 => .{ .num = 1, .final = 'P' },
        code.f1 + 1 => .{ .num = 1, .final = 'Q' },
        // Not `ESC[R`: that is the answer to "where is the cursor".
        code.f1 + 2 => .{ .num = 13, .final = '~' },
        code.f1 + 3 => .{ .num = 1, .final = 'S' },
        code.f1 + 4 => .{ .num = 15, .final = '~' },
        code.f1 + 5...code.f1 + 9 => .{ .num = c - (code.f1 + 5) + 17, .final = '~' },
        code.f1 + 10, code.f1 + 11 => .{ .num = c - (code.f1 + 10) + 23, .final = '~' },
        else => .{ .num = c, .final = 'u' },
    };
}

/// The bytes for `key`, written into `buf`; `error.NoSpaceLeft` only with
/// a long text.
pub fn encode(key: Key, f: Flags, buf: []u8) error{NoSpaceLeft}!Out {
    if (key.action == .release and !f.events) return .none;
    const plain = key.mods.withoutLocks().none();
    const sequences = f.disambiguate or f.all;
    const k = if (sequences) key.code else withoutKeypad(key.code);
    if (!f.all) {
        if (isModifier(k)) return .none;
        if (key.text.len > 0 and key.action != .release) return .{ .bytes = try copy(buf, key.text) };
        // These stay as they were, so `reset` can be typed after a program
        // died with the flags on; a release would then be typed too.
        if (plain) switch (k) {
            code.enter, code.tab, code.backspace => {
                if (key.action == .release) return .none;
                return .{ .bytes = try copy(buf, switch (k) {
                    code.enter => "\r",
                    code.tab => "\t",
                    else => "\x7f",
                }) };
            },
            else => {},
        };
    }
    if (!sequences) {
        // Only 4 or 16: they change nothing alone.
        if (!f.events) return .legacy;
        // Only releases and repeats asked for: a press is what it was,
        // where the old encoding has one for it.
        if (key.action == .press and (types(k) or (plain and k == code.escape))) return .legacy;
    }
    var w: std.Io.Writer = .fixed(buf);
    write(key, k, f, &w) catch return error.NoSpaceLeft;
    return .{ .bytes = w.buffered() };
}

fn copy(buf: []u8, s: []const u8) error{NoSpaceLeft}![]const u8 {
    if (s.len > buf.len) return error.NoSpaceLeft;
    @memcpy(buf[0..s.len], s);
    return buf[0..s.len];
}

fn write(key: Key, k: u21, f: Flags, w: *std.Io.Writer) std.Io.Writer.Error!void {
    const how = form(k);
    const shifted = if (f.alternates and key.mods.shift and key.shifted != k) key.shifted else 0;
    const us = if (f.alternates and key.us != k) key.us else 0;
    const text = if (f.text and f.all and key.action != .release) key.text else "";
    const event = f.events and key.action != .press;
    const mods: u16 = @as(u16, @as(u8, @bitCast(key.mods))) + 1;
    const second = mods != 1 or event;

    try w.writeAll("\x1b[");
    if (how.num != 1 or second or text.len > 0) try w.print("{d}", .{how.num});
    if (shifted != 0) try w.print(":{d}", .{shifted});
    if (us != 0) try w.print("{s}{d}", .{ if (shifted == 0) "::" else ":", us });
    if (second or text.len > 0) try w.writeByte(';');
    if (second) try w.print("{d}", .{mods});
    if (event) try w.print(":{d}", .{@intFromEnum(key.action)});
    if (text.len > 0) {
        var sep: u8 = ';';
        var it = (std.unicode.Utf8View.init(text) catch return error.WriteFailed).iterator();
        while (it.nextCodepoint()) |cp| {
            try w.print("{c}{d}", .{ sep, cp });
            sep = ':';
        }
    }
    try w.writeByte(how.final);
}

/// Text that can go into a sequence: no control characters.
pub fn printable(text: []const u8) bool {
    var it = (std.unicode.Utf8View.init(text) catch return false).iterator();
    while (it.nextCodepoint()) |cp| if (cp < 0x20 or (cp >= 0x7f and cp < 0xa0)) return false;
    return text.len > 0;
}

// ------------------------------------------------------------ tests

fn expectKey(want: ?[]const u8, key: Key, flags: u5) !void {
    var buf: [256]u8 = undefined;
    const got = try encode(key, @bitCast(flags), &buf);
    if (want) |x| {
        if (got != .bytes) return error.NothingSent;
        try std.testing.expectEqualStrings(x, got.bytes);
    } else try std.testing.expect(got == .none);
}

test "the spec's examples" {
    // Ctrl+Shift+A: always the key without Shift.
    try expectKey("\x1b[97;6u", .{ .code = 'a', .shifted = 'A', .mods = .{ .ctrl = true, .shift = true } }, 1);
    // Text: shift+a → 65; alt+a that typed å without a key known → 0.
    try expectKey("\x1b[97;2;65u", .{ .code = 'a', .shifted = 'A', .mods = .{ .shift = true }, .text = "A" }, 0b11000);
    try expectKey("\x1b[0;;229u", .{ .code = 0, .text = "å" }, 0b11000);
    // Cyrillic Ctrl+С: the key at c's place on a US keyboard.
    try expectKey("\x1b[1089::99;5u", .{ .code = 0x441, .shifted = 0x421, .us = 'c', .mods = .{ .ctrl = true } }, 5);
    // Enter, Tab, Backspace stay typeable after a crash, and have no release.
    try expectKey("\r", .{ .code = code.enter }, 3);
    try expectKey(null, .{ .code = code.enter, .action = .release }, 3);
    try expectKey("\x1b[13;1:3u", .{ .code = code.enter, .action = .release }, 11);
    // Told apart at last.
    try expectKey("\x1b[105;5u", .{ .code = 'i', .mods = .{ .ctrl = true } }, 1);
    try expectKey("\t", .{ .code = code.tab }, 1);
    try expectKey("\x1b[13;2u", .{ .code = code.enter, .mods = .{ .shift = true } }, 1);
}

test "flags that change nothing alone" {
    var buf: [64]u8 = undefined;
    const ctrl_a: Key = .{ .code = 'a', .mods = .{ .ctrl = true } };
    for ([_]u5{ 4, 16, 20 }) |f| try std.testing.expect(try encode(ctrl_a, @bitCast(f), &buf) == .legacy);
    try std.testing.expect(try encode(ctrl_a, @bitCast(@as(u5, 2)), &buf) == .legacy);
    try expectKey("\x1b[97;5:2u", .{ .code = 'a', .mods = .{ .ctrl = true }, .action = .repeat }, 2);
    try expectKey("\x1b[27;1:3u", .{ .code = code.escape, .action = .release }, 2);
}

test "a text too long for the buffer" {
    var buf: [16]u8 = undefined;
    try std.testing.expectError(error.NoSpaceLeft, encode(.{ .code = 0, .text = "longer than that" }, Flags.from(24), &buf));
    try std.testing.expect(printable("a漢😀"));
    try std.testing.expect(!printable("a\x1b") and !printable("\u{9b}") and !printable(""));
}

test "flags: push, pop, set" {
    const t = std.testing;
    var s: Stack = .{};
    s.push(Flags.from(1));
    s.push(Flags.from(5));
    try t.expectEqual(Flags.from(5), s.now);
    s.set(Flags.from(2), 2);
    try t.expectEqual(Flags.from(7), s.now);
    s.set(Flags.from(4), 3);
    try t.expectEqual(Flags.from(3), s.now);
    s.set(Flags.from(9), 7); // no such mode
    try t.expectEqual(Flags.from(3), s.now);
    s.pop(1);
    try t.expectEqual(Flags.from(1), s.now);
    s.pop(1);
    try t.expect(!s.now.any());
    // More than there are: everything off.
    s.set(Flags.from(31), 1);
    s.push(Flags.from(1));
    s.pop(9);
    try t.expect(!s.now.any() and s.n == 0);
    // Full: the oldest goes.
    s.set(Flags.from(16), 1);
    for (0..40) |i| s.push(Flags.from(@intCast(i % 8)));
    try t.expectEqual(Flags.from(7), s.now);
    s.pop(Stack.max - 1);
    try t.expectEqual(Flags.from(0), s.now); // push 25 of 40: 24 % 8
}

test "as kitty encodes them" {
    // `test/kitty-keys.py` writes the table with kitty's own encoder.
    const table = @embedFile("kitty_keys_test.txt");
    var lines = std.mem.tokenizeScalar(u8, table, '\n');
    var n: usize = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var p = std.mem.splitScalar(u8, line, ' ');
        const flags = try std.fmt.parseInt(u5, p.next().?, 10);
        const key: Key = .{
            .code = try std.fmt.parseInt(u21, p.next().?, 10),
            .shifted = try std.fmt.parseInt(u21, p.next().?, 10),
            .us = try std.fmt.parseInt(u21, p.next().?, 10),
            .mods = @bitCast(try std.fmt.parseInt(u8, p.next().?, 10)),
            .action = @enumFromInt(try std.fmt.parseInt(u2, p.next().?, 10)),
            .text = undefined,
        };
        var k = key;
        var tb: [64]u8 = undefined;
        k.text = try std.fmt.hexToBytes(&tb, p.next().?);
        var wb: [64]u8 = undefined;
        const want = try std.fmt.hexToBytes(&wb, p.next().?);
        var buf: [128]u8 = undefined;
        const got: []const u8 = switch (try encode(k, @bitCast(flags), &buf)) {
            .bytes => |b| b,
            .none => "",
            .legacy => return error.Legacy,
        };
        std.testing.expectEqualStrings(want, got) catch |e| {
            std.debug.print("line: {s}\n", .{line});
            return e;
        };
        n += 1;
    }
    try std.testing.expect(n > 1000);
}
