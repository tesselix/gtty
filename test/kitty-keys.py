# SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes the table src/core/kitty_keys.zig is tested against, with kitty's
# own encoder (kitty must be installed):
#   kitty +launch test/kitty-keys.py > src/core/kitty_keys_test.txt
# A line: flags, key, shifted key, US key, modifiers, event (1 press, 2
# repeat, 3 release), the text (hex), what kitty sends (hex).
# Only flag sets with 1 or 8: without them gtty's old encoding is used.
import kitty.fast_data_types as f

SHIFT, ALT, CTRL, SUPER, CAPS, NUM = (
    f.GLFW_MOD_SHIFT, f.GLFW_MOD_ALT, f.GLFW_MOD_CONTROL,
    f.GLFW_MOD_SUPER, f.GLFW_MOD_CAPS_LOCK, f.GLFW_MOD_NUM_LOCK)
BITS = {SHIFT: 1, ALT: 2, CTRL: 4, SUPER: 8, CAPS: 64, NUM: 128}
EVENTS = {1: f.GLFW_PRESS, 2: f.GLFW_REPEAT, 3: f.GLFW_RELEASE}
FLAGS = (1, 3, 5, 8, 11, 31)

print('# SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar')
print('# SPDX-License-Identifier: GPL-3.0-or-later')
print('# Written by test/kitty-keys.py: see there.')


def line(key, shifted, us, mods, text):
    bits = sum(b for m, b in BITS.items() if mods & m)
    for flags in FLAGS:
        for ev, action in EVENTS.items():
            t = '' if ev == 3 else text
            out = f.encode_key_for_tty(
                key=key, shifted_key=shifted, alternate_key=us, mods=mods,
                action=action, key_encoding_flags=flags, text=t)
            print(flags, key, shifted, us, bits, ev, t.encode().hex(), out.encode().hex())


# Keys that type: a letter, a digit, a Cyrillic letter, the space bar.
for key, shifted, us in ((97, 65, 0), (51, 35, 0), (0x441, 0x421, 99), (32, 0, 0)):
    line(key, shifted, us, 0, chr(key))
    line(key, shifted, us, SHIFT, chr(shifted or key))
    for mods in (ALT, CTRL, SHIFT | CTRL, SHIFT | ALT, CTRL | ALT, SUPER, CTRL | CAPS):
        line(key, shifted, us, mods, '')
line(97, 65, 0, CAPS, 'A')
line(f.GLFW_FKEY_KP_0 + 1, 0, 0, NUM, '1')
# Every key with a name.
for key in range(f.GLFW_FKEY_ESCAPE, f.GLFW_FKEY_ISO_LEVEL5_SHIFT + 1):
    line(key, 0, 0, 0, '')
for key in (f.GLFW_FKEY_ESCAPE, f.GLFW_FKEY_ENTER, f.GLFW_FKEY_TAB, f.GLFW_FKEY_BACKSPACE,
            f.GLFW_FKEY_UP, f.GLFW_FKEY_HOME, f.GLFW_FKEY_DELETE, f.GLFW_FKEY_F1, f.GLFW_FKEY_F3,
            f.GLFW_FKEY_F5, f.GLFW_FKEY_KP_ENTER, f.GLFW_FKEY_LEFT_SHIFT):
    for mods in (SHIFT, CTRL, SHIFT | ALT, CAPS, NUM):
        line(key, 0, 0, mods, '')
