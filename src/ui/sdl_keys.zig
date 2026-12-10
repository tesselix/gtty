// SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
// SPDX-License-Identifier: GPL-3.0-or-later

//! SDL's keys as the kitty keyboard protocol names them
//! (core/kitty_keys.zig).

const std = @import("std");
const builtin = @import("builtin");
const c = @import("../c.zig").c;
const kitty = @import("../core/kitty_keys.zig");
const code = kitty.code;

/// A key event as SDL gave it. `scancode` unknown (a script's key): the
/// place the key has in the layout.
pub const Press = struct {
    key: c.SDL_Keycode,
    scancode: c.SDL_Scancode = c.SDL_SCANCODE_UNKNOWN,
    mod: c.SDL_Keymod = 0,
    repeat: bool = false,

    /// The same physical key.
    pub fn same(a: Press, b: Press) bool {
        if (a.scancode != c.SDL_SCANCODE_UNKNOWN and b.scancode != c.SDL_SCANCODE_UNKNOWN) return a.scancode == b.scancode;
        return a.key == b.key;
    }
};

/// The protocol's key for `p`; null: one it has no number for.
pub fn kittyKey(p: Press, action: kitty.Action) ?kitty.Key {
    const m = mods(p.mod);
    if (named(p.key, p.mod)) |n| return .{ .code = n, .mods = m, .action = action };
    if (p.key & (c.SDLK_SCANCODE_MASK | c.SDLK_EXTENDED_MASK) != 0) return null;
    const sc = if (p.scancode != c.SDL_SCANCODE_UNKNOWN) p.scancode else c.SDL_GetScancodeFromKey(p.key, null);
    // SDL gives a Cyrillic key as the Latin letter at its place; the layout
    // knows what it types.
    const plain = character(c.SDL_GetKeyFromScancode(sc, c.SDL_KMOD_NONE, false)) orelse character(p.key) orelse return null;
    return .{
        .code = plain,
        .shifted = character(c.SDL_GetKeyFromScancode(sc, c.SDL_KMOD_SHIFT, false)) orelse 0,
        .us = usCharacter(sc),
        .mods = m,
        .action = action,
    };
}

/// `k` (made from `p`) as a program with flags `f` gets it. With a Hebrew
/// or Cyrillic layout Ctrl+I is Ctrl+ן by the protocol, next to the Latin
/// key if the program asked for that (flag 4). One that didn't, as Neovim,
/// would lose all its shortcuts: it gets the Latin letter, as it did
/// without the protocol.
pub fn forProgram(k: kitty.Key, p: Press, f: kitty.Flags) kitty.Key {
    const shortcut = p.mod & (c.SDL_KMOD_CTRL | c.SDL_KMOD_ALT) != 0;
    if (f.alternates or !shortcut or k.text.len > 0 or k.code < 0x80 or !kitty.types(k.code)) return k;
    // SDL names the letter keys of such layouts by their Latin letters.
    if (p.key < c.SDLK_A or p.key > c.SDLK_Z) return k;
    var latin = k;
    latin.code = @intCast(p.key);
    latin.shifted = std.ascii.toUpper(@intCast(p.key));
    return latin;
}

pub fn mods(m: c.SDL_Keymod) kitty.Mods {
    return .{
        .shift = m & c.SDL_KMOD_SHIFT != 0,
        .alt = m & c.SDL_KMOD_ALT != 0,
        .ctrl = m & c.SDL_KMOD_CTRL != 0,
        .super = m & c.SDL_KMOD_GUI != 0,
        .caps = m & c.SDL_KMOD_CAPS != 0,
        // A Mac has no Num Lock.
        .num = builtin.os.tag != .macos and m & c.SDL_KMOD_NUM != 0,
    };
}

fn character(key: c.SDL_Keycode) ?u21 {
    if (key < 0x20 or key == 0x7f or key & (c.SDLK_SCANCODE_MASK | c.SDLK_EXTENDED_MASK) != 0 or key > 0x10ffff) return null;
    return @intCast(key);
}

/// What the key at this place types on a US keyboard.
fn usCharacter(sc: c.SDL_Scancode) u21 {
    if (sc >= c.SDL_SCANCODE_A and sc <= c.SDL_SCANCODE_Z) return @intCast('a' + (sc - c.SDL_SCANCODE_A));
    if (sc >= c.SDL_SCANCODE_1 and sc <= c.SDL_SCANCODE_9) return @intCast('1' + (sc - c.SDL_SCANCODE_1));
    return switch (sc) {
        c.SDL_SCANCODE_0 => '0',
        c.SDL_SCANCODE_SPACE => ' ',
        c.SDL_SCANCODE_MINUS => '-',
        c.SDL_SCANCODE_EQUALS => '=',
        c.SDL_SCANCODE_LEFTBRACKET => '[',
        c.SDL_SCANCODE_RIGHTBRACKET => ']',
        c.SDL_SCANCODE_BACKSLASH, c.SDL_SCANCODE_NONUSHASH => '\\',
        c.SDL_SCANCODE_SEMICOLON => ';',
        c.SDL_SCANCODE_APOSTROPHE => '\'',
        c.SDL_SCANCODE_GRAVE => '`',
        c.SDL_SCANCODE_COMMA => ',',
        c.SDL_SCANCODE_PERIOD => '.',
        c.SDL_SCANCODE_SLASH => '/',
        else => 0,
    };
}

fn named(key: c.SDL_Keycode, mod: c.SDL_Keymod) ?u21 {
    if (key >= c.SDLK_F1 and key <= c.SDLK_F12) return @intCast(code.f1 + (key - c.SDLK_F1));
    if (key >= c.SDLK_F13 and key <= c.SDLK_F24) return @intCast(code.f1 + 12 + (key - c.SDLK_F13));
    // The keypad moves the cursor while Num Lock is off (not on a Mac).
    if (builtin.os.tag != .macos and mod & c.SDL_KMOD_NUM == 0) switch (key) {
        c.SDLK_KP_0 => return code.kp_insert,
        c.SDLK_KP_1 => return code.kp_end,
        c.SDLK_KP_2 => return code.kp_down,
        c.SDLK_KP_3 => return code.kp_page_down,
        c.SDLK_KP_4 => return code.kp_left,
        c.SDLK_KP_5 => return code.kp_begin,
        c.SDLK_KP_6 => return code.kp_right,
        c.SDLK_KP_7 => return code.kp_home,
        c.SDLK_KP_8 => return code.kp_up,
        c.SDLK_KP_9 => return code.kp_page_up,
        c.SDLK_KP_PERIOD => return code.kp_delete,
        else => {},
    };
    if (key >= c.SDLK_KP_1 and key <= c.SDLK_KP_9) return @intCast(code.kp_0 + 1 + (key - c.SDLK_KP_1));
    return switch (key) {
        c.SDLK_ESCAPE => code.escape,
        c.SDLK_RETURN => code.enter,
        c.SDLK_TAB => code.tab,
        c.SDLK_BACKSPACE => code.backspace,
        c.SDLK_INSERT => code.insert,
        c.SDLK_DELETE => code.delete,
        c.SDLK_LEFT => code.left,
        c.SDLK_RIGHT => code.right,
        c.SDLK_UP => code.up,
        c.SDLK_DOWN => code.down,
        c.SDLK_PAGEUP => code.page_up,
        c.SDLK_PAGEDOWN => code.page_down,
        c.SDLK_HOME => code.home,
        c.SDLK_END => code.end,
        c.SDLK_CAPSLOCK => code.caps_lock,
        c.SDLK_SCROLLLOCK => code.scroll_lock,
        c.SDLK_NUMLOCKCLEAR => code.num_lock,
        c.SDLK_PRINTSCREEN => code.print_screen,
        c.SDLK_PAUSE => code.pause,
        c.SDLK_APPLICATION, c.SDLK_MENU => code.menu,
        c.SDLK_KP_0 => code.kp_0,
        c.SDLK_KP_PERIOD, c.SDLK_KP_DECIMAL => code.kp_decimal,
        c.SDLK_KP_DIVIDE => code.kp_divide,
        c.SDLK_KP_MULTIPLY => code.kp_multiply,
        c.SDLK_KP_MINUS => code.kp_subtract,
        c.SDLK_KP_PLUS => code.kp_add,
        c.SDLK_KP_ENTER => code.kp_enter,
        c.SDLK_KP_EQUALS => code.kp_equal,
        c.SDLK_KP_COMMA => code.kp_separator,
        c.SDLK_MEDIA_PLAY => code.media_play,
        c.SDLK_MEDIA_PAUSE => code.media_pause,
        c.SDLK_MEDIA_PLAY_PAUSE => code.media_play_pause,
        c.SDLK_MEDIA_STOP => code.media_stop,
        c.SDLK_MEDIA_FAST_FORWARD => code.media_fast_forward,
        c.SDLK_MEDIA_REWIND => code.media_rewind,
        c.SDLK_MEDIA_NEXT_TRACK => code.media_next,
        c.SDLK_MEDIA_PREVIOUS_TRACK => code.media_previous,
        c.SDLK_MEDIA_RECORD => code.media_record,
        c.SDLK_VOLUMEDOWN => code.volume_down,
        c.SDLK_VOLUMEUP => code.volume_up,
        c.SDLK_MUTE => code.volume_mute,
        c.SDLK_LSHIFT => code.left_shift,
        c.SDLK_LCTRL => code.left_control,
        c.SDLK_LALT => code.left_alt,
        c.SDLK_LGUI => code.left_super,
        c.SDLK_LHYPER => code.left_hyper,
        c.SDLK_LMETA => code.left_meta,
        c.SDLK_RSHIFT => code.right_shift,
        c.SDLK_RCTRL => code.right_control,
        c.SDLK_RALT => code.right_alt,
        c.SDLK_RGUI => code.right_super,
        c.SDLK_RHYPER => code.right_hyper,
        c.SDLK_RMETA => code.right_meta,
        c.SDLK_MODE => code.level3_shift,
        c.SDLK_LEVEL5_SHIFT => code.level5_shift,
        else => null,
    };
}

test "SDL's keys as the protocol's" {
    const t = std.testing;
    // Without a keyboard SDL's own (US) layout answers.
    const a = kittyKey(.{ .key = c.SDLK_A, .mod = c.SDL_KMOD_LCTRL | c.SDL_KMOD_LSHIFT }, .press).?;
    try t.expectEqual(@as(u21, 'a'), a.code);
    try t.expectEqual(@as(u21, 'A'), a.shifted);
    try t.expectEqual(@as(u21, 'a'), a.us);
    try t.expect(a.mods.ctrl and a.mods.shift and !a.mods.alt);
    const i = kittyKey(.{ .key = c.SDLK_1, .scancode = c.SDL_SCANCODE_1 }, .release).?;
    try t.expectEqual(@as(u21, '!'), i.shifted);
    try t.expectEqual(@as(u21, code.f1 + 11), kittyKey(.{ .key = c.SDLK_F12 }, .press).?.code);
    try t.expectEqual(@as(u21, code.f1 + 12), kittyKey(.{ .key = c.SDLK_F13 }, .press).?.code);
    try t.expectEqual(@as(u21, code.kp_0 + 9), kittyKey(.{ .key = c.SDLK_KP_9, .mod = c.SDL_KMOD_NUM }, .press).?.code);
    if (builtin.os.tag != .macos) try t.expectEqual(@as(u21, code.kp_page_up), kittyKey(.{ .key = c.SDLK_KP_9 }, .press).?.code);
    try t.expect(kittyKey(.{ .key = c.SDLK_SYSREQ }, .press) == null);
}

test "shortcuts with a Hebrew layout" {
    const t = std.testing;
    const p: Press = .{ .key = c.SDLK_I, .mod = c.SDL_KMOD_LCTRL };
    const k: kitty.Key = .{ .code = 0x5df, .us = 'i', .mods = .{ .ctrl = true } };
    try t.expectEqual(@as(u21, 'i'), forProgram(k, p, .from(3)).code);
    try t.expectEqual(@as(u21, 0x5df), forProgram(k, p, .from(5)).code); // it gets both
    try t.expectEqual(@as(u21, 0x5df), forProgram(k, .{ .key = c.SDLK_I }, .from(9)).code); // typing
    // ö on a German one is a letter of its own.
    try t.expectEqual(@as(u21, 0xf6), forProgram(.{ .code = 0xf6 }, .{ .key = 0xf6, .mod = c.SDL_KMOD_LCTRL }, .from(1)).code);
}
