# SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes the table of src/core/grapheme.zig (which characters belong
# together, UAX #29) and the file it is tested against, from Unicode's data:
#   python3 test/grapheme-table.py [folder with the files]
# The files come from https://www.unicode.org/Public/16.0.0/ucd/ when no
# folder is given. Same Unicode version as wcwidth.zig: move both together.
import os
import re
import sys
import urllib.request

VERSION = '16.0.0'
BASE = f'https://www.unicode.org/Public/{VERSION}/ucd/'
FILES = ('auxiliary/GraphemeBreakProperty.txt', 'DerivedCoreProperties.txt',
         'emoji/emoji-data.txt', 'auxiliary/GraphemeBreakTest.txt')
CORE = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'src', 'core')
HEAD = '''{0} SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
{0} SPDX-License-Identifier: GPL-3.0-or-later
{0} Written by test/grapheme-table.py from Unicode {1}: see there.
'''


def read(name):
    if len(sys.argv) > 1:
        with open(os.path.join(sys.argv[1], os.path.basename(name)), encoding='utf-8') as f:
            return f.read()
    with urllib.request.urlopen(BASE + name) as r:
        return r.read().decode('utf-8')


def props(text, want):
    """{code point: value} of the lines 'XXXX..YYYY ; value' that `want` keeps."""
    out = {}
    for ln in text.splitlines():
        ln = ln.split('#')[0].strip()
        if not ln:
            continue
        cols = [c.strip() for c in ln.split(';')]
        v = want(cols[1:])
        if v is None:
            continue
        lo, _, hi = cols[0].partition('..')
        for cp in range(int(lo, 16), int(hi or lo, 16) + 1):
            out[cp] = v
    return out


gbp, core, emoji, tests = (read(f) for f in FILES)
for text in (gbp, tests):
    assert VERSION in text.splitlines()[0], text.splitlines()[0]

gcb = props(gbp, lambda c: c[0])
incb = props(core, lambda c: c[1] if c[0] == 'InCB' else None)
pict = props(emoji, lambda c: 'pict' if c[0] == 'Extended_Pictographic' else None)

# One class per character: the break property, split where the rule for
# Indic conjuncts (GB9c) or for emoji (GB11) needs more.
NAMES = {
    ('CR', None): 'cr', ('LF', None): 'lf', ('Control', None): 'control',
    ('Extend', None): 'extend', ('Extend', 'Extend'): 'extend_conjunct',
    ('Extend', 'Linker'): 'linker', ('ZWJ', 'Extend'): 'zwj',
    ('Regional_Indicator', None): 'regional', ('Prepend', None): 'prepend',
    ('SpacingMark', None): 'spacing', ('L', None): 'l', ('V', None): 'v',
    ('T', None): 't', (None, 'Consonant'): 'consonant',
}
cls = {}
for cp in set(gcb) | set(incb) | set(pict):
    g, i = gcb.get(cp), incb.get(cp)
    if g in ('LV', 'LVT'):  # worked out from the code point
        assert 0xAC00 <= cp <= 0xD7A3 and (g == 'LV') == ((cp - 0xAC00) % 28 == 0)
        continue
    if cp in pict:
        assert g is None and i is None, hex(cp)
        cls[cp] = 'pictographic'
    else:
        cls[cp] = NAMES[(g, i)]  # an unknown pair: the rules changed, look

ranges = []
for cp in sorted(cls):
    if ranges and ranges[-1][1] == cp - 1 and ranges[-1][2] == cls[cp]:
        ranges[-1][1] = cp
    else:
        ranges.append([cp, cp, cls[cp]])

with open(os.path.join(CORE, 'grapheme_table.zig'), 'w', encoding='utf-8') as f:
    f.write(HEAD.format('//', VERSION))
    f.write('''
//! Ranges of characters with a grapheme class other than `.other`, sorted;
//! Hangul syllables are left out (`grapheme.classOf` works them out).

const Class = @import("grapheme.zig").Class;

pub const Range = struct { u21, u21, Class };

pub const ranges = [_]Range{
''')
    for lo, hi, c in ranges:
        f.write(f'    .{{ 0x{lo:X}, 0x{hi:X}, .{c} }},\n')
    f.write('};\n')

# Unicode's own test: "÷ 0061 × 0308 ÷" becomes "0061 0308", with "/"
# where the text breaks.
with open(os.path.join(CORE, 'grapheme_test.txt'), 'w', encoding='utf-8') as f:
    f.write(HEAD.format('#', VERSION))
    n = 0
    for ln in tests.splitlines():
        ln = ln.split('#')[0].strip()
        if not ln:
            continue
        assert ln.startswith('÷') and ln.endswith('÷')
        s = ln[1:-1].replace('×', ' ').replace('÷', '/')
        f.write(re.sub(r'\s+', ' ', s).strip() + '\n')
        n += 1
print(len(ranges), 'ranges,', n, 'tests')
