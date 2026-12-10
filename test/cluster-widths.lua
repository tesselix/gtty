-- SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Writes the widths gtty's clusters (mode 2027) are tested against, as
-- Neovim counts them:
--   nvim --headless -u NONE -l test/cluster-widths.lua > src/core/cluster_widths_test.txt
-- A line: cells, the characters (hex, "+" between them), a name.
-- With a file as argument (Unicode's emoji-test.txt) its emoji instead.
local samples = {
  { 'man', '👨' }, { 'family', '👨‍👩‍👧' }, { 'family of four', '👨‍👩‍👧‍👦' }, { 'farmer', '🧑‍🌾' },
  { 'two men kissing, skin tones', '👨🏻‍❤️‍💋‍👨🏼' }, { 'thumb, skin tone', '👍🏽' }, { 'skin tone alone', '🏽' },
  { 'flag', '🇮🇱' }, { 'half a flag', '🇮' }, { 'a flag and a half', '🇮🇱🇮' }, { 'two flags', '🇮🇱🇺🇸' },
  { 'keycap 1', '1️⃣' }, { 'keycap #', '#️⃣' }, { '1 and U+20E3 only', '1⃣' }, { '1 and U+FE0F only', '1\u{FE0F}' },
  { 'heart as emoji', '❤️' }, { 'heart', '❤' }, { 'heart as text', '❤\u{FE0E}' }, { 'emoji as text', '😀\u{FE0E}' },
  { 'heart on fire', '❤️‍🔥' }, { 'copyright as emoji', '©️' }, { 'check as emoji', '✔️' }, { 'letter and U+FE0F', 'a\u{FE0F}' },
  { 'rainbow flag', '🏳️‍🌈' }, { 'pirate flag', '🏴‍☠️' }, { 'white flag as emoji', '🏳️' }, { 'white flag', '🏳' },
  { 'England', '🏴󠁧󠁢󠁥󠁮󠁧󠁿' }, { 'pointing up', '☝' }, { 'pointing up, skin tone', '☝🏽' },
  { 'man with a ball, skin tone', '⛹🏽‍♂️' }, { 'detective, skin tone', '🕵🏽‍♂️' },
  { 'detective, skin tone, no ZWJ', '🕵🏾' },
  { 'ZWJ emoji no font has', '😀‍🍕' }, { 'another', '🍕‍🚀‍🐢' }, { 'ZWJ at the end', '👨‍' },
  { 'Hebrew points', 'שָׁ' }, { 'Hebrew word', 'שָׁלוֹם' }, { 'accent', 'e\u{301}' }, { 'four accents', 'e\u{301}\u{302}\u{303}\u{304}' },
  { 'Arabic word', 'مَرحَبًا' },
  { 'Devanagari ka', 'क' }, { 'Devanagari ki', 'कि' }, { 'Devanagari kaa', 'का' }, { 'Devanagari ke', 'के' },
  { 'Devanagari ksha', 'क्ष' }, { 'Devanagari strii', 'स्त्री' }, { 'Devanagari namaste', 'नमस्ते' },
  { 'Bengali ko', 'কো' }, { 'Tamil ni', 'நி' }, { 'Thai with marks', 'ที่' }, { 'Thai kam', 'กำ' }, { 'Malayalam with a prefix', 'ൎക' },
  { 'Hangul parts L V T', '\u{1112}\u{1161}\u{11AB}' }, { 'Hangul parts L V', '\u{1112}\u{1161}' }, { 'Hangul part L', '\u{1112}' },
  { 'Hangul parts L L', '\u{1100}\u{1100}' }, { 'Hangul syllable and T', '\u{D558}\u{11AB}' }, { 'Hangul syllable', '한' },
  { 'half-width kana, voiced', 'ｶﾞ' }, { 'CJK', '漢' }, { 'CJK with a variation selector', '漢\u{E0100}' },
}

local file = _G.arg and _G.arg[1]
if file then
  samples = {}
  for ln in io.lines(file) do
    local cps, name = ln:match('^([%x ]-)%s*;.-# %S+ (.*)$')
    if cps then
      local s = ''
      for h in cps:gmatch('%x+') do s = s .. vim.fn.nr2char(tonumber(h, 16), true) end
      samples[#samples + 1] = { name, s }
    end
  end
else
  io.write('# SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar\n')
  io.write('# SPDX-License-Identifier: GPL-3.0-or-later\n')
  io.write('# Written by test/cluster-widths.lua (Neovim ' .. tostring(vim.version()) .. '): see there.\n')
end
for _, s in ipairs(samples) do
  local hex = {}
  for _, cp in ipairs(vim.fn.str2list(s[2], true)) do hex[#hex + 1] = string.format('%X', cp) end
  io.write(string.format('%d %s %s\n', vim.fn.strdisplaywidth(s[2]), table.concat(hex, '+'), s[1]))
end
