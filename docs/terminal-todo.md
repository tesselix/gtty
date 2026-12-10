# Terminal work left to do

Work plan for the terminal features gtty still lacks, written 2026-12-10.
Each task stands alone: one task, one branch, one pull request. The order
is the recommended one. `CLAUDE.md` has the rules for the whole project;
this file has what is specific to these tasks.

| # | Task | Size | Needs a decision first |
|---|---|---|---|
| 1 | [Emoji at full width in the prompt](#1-emoji-at-full-width-in-the-prompt) | small | no |
| 2 | [Smooth redraws (mode 2026)](#2-smooth-redraws-mode-2026) | small | no |
| 3 | [Kitty keyboard protocol](#3-kitty-keyboard-protocol) | medium | no |
| 4 | [Whole emoji (mode 2027)](#4-whole-emoji-mode-2027): done 2026-12-10 | medium to large | decided: HarfBuzz at run time |
| 5 | [Images (kitty graphics protocol)](#5-images-kitty-graphics-protocol) | large, in 4 steps | yes: limits |
| 6 | [Checks and leftovers](#6-checks-and-leftovers) | small | no |

Left out on purpose: Sixel images, and a terminfo entry of gtty's own
(`TERM=xterm-256color` works on every host; a new name would break ssh).

## For every task

**Before you start**
- Check the branch (`git branch --show-current`). On `main`, or on a branch
  for something else, stop and ask for a switch. The maintainer does all git
  work: leave the changes in the working tree.
- Line numbers below were right on 2026-12-10. Trust the names, not the
  numbers.

**Rules that apply to all of them**
- A program must **ask** for the new behavior. With nothing asked, every
  byte gtty sends and every cell it draws stays as it is today.
- A program can be killed with a mode still on. Every mode goes off where
  `mouseOff()` is called in `src/core/Screen.zig`: the shell's A and D
  marks, and `ESC c`.
- Programs find features by asking, then sending `ESC[c`. Answer in order
  and before the `ESC[c` reply, or they decide the feature is missing.
  `Screen.reply` drops an answer that doesn't fit in `reply_buf`.
- Program output is untrusted: put a limit on every buffer, stack and size.
- Parsing and encoding go in pure code with unit tests; drawing and SDL
  events stay out of it.

**Done means**
1. Unit tests, and a `test/<name>.gt` script whose screenshots you looked at.
2. `zig build test` passes; `zig build` after it (the tests don't reinstall
   the binary).
3. The Linux build compiles:
   `zig build -Dbundled-sdl -Dtarget=x86_64-linux-gnu.2.31 -p <scratch folder>`
4. Tried with one real program named in the task, not only the script.
5. `CLAUDE.md`, `docs/guide.md` and the UX doc say what it does. The README's
   "Old terminal annoyances, fixed" gets a line only once it works.
6. The report says what was not tried, Linux above all.

## 1. Emoji at full width in the prompt

**Problem.** The gtty prompt gives every character one cell, so 😀 and 漢 are
squeezed. The new emoji picker makes this easy to see.

**Where.** `src/ui/Prompt.zig`: `draw` and `posAt` both count characters as
columns (`lay`, `start`, `first`, `next`). Widths come from
`wcwidth.width`; `Gfx.glyphCells` already draws in two cells.

**Do**
1. Write one pure function that places the text: for each character its row
   and column, from the two line widths. A wide character that doesn't fit
   at the end of the first line goes to the second. Zero-width characters
   take no cell and are drawn with the character before.
2. Use it for drawing, the selection's background, the cursor, the mouse
   (`posAt`) and the scrolling that keeps the cursor visible.
3. ← / →, Backspace and Delete treat a character and its zero-width
   followers as one.
4. Do the same for the single-line fields: the find box (`JobWindow.find_text`)
   and the fields in `Modal`, `Peek`, `Dialog`, `EnvView`, `SettingsWindow`
   and `SessionsWindow`. Share the function through `LineEdit.zig`.

**Test.** Type `a😀漢é b` (é as `e` + U+0301); click between each pair, select
across the emoji, fill both lines so the wide character falls on the edge.
Extend `test/prompt-edit.gt`.

## 2. Smooth redraws (mode 2026)

**Problem.** A program redraws in several writes and gtty can show a half-drawn
frame. `settle_ms` in `JobWindow.pump` only guesses when a frame is done.

**Spec.** [Synchronized output](https://github.com/contour-terminal/vt-extensions/blob/master/synchronized-output.md).
`ESC[?2026h` starts a frame, `ESC[?2026l` ends it.

**Do**
1. **Answer mode questions** (DECRQM), which tasks 2 and 4 both need.
   `ESC[?<mode>$p` is answered with `ESC[?<mode>;<v>$y`: 1 on, 2 off, 0
   unknown. Today `dispatchCsi` returns at once for any sequence with `$` in
   it (`csi_other`), so keep that byte. Answer for every mode `privateMode`
   knows, not just 2026.
2. **Hold the output back.** The screen is changed in place, so don't feed it
   half a frame: after `ESC[?2026h`, keep the bytes in a buffer in the job
   window until `ESC[?2026l`, then feed them all in one go. `feed` has to stop
   right after the start sequence and say how much it read. The end sequence
   can be split over two reads.
3. **Never hold for long.** Feed what is there after 150 ms, at 4 MB, when the
   job exits, and before the window is handed to another gtty.
4. Write to the log (`w.log`) as the bytes come, as now. `Screen.fed` must
   still match the log's offsets, since copying the last output relies on it.

**Watch out.** The held bytes count against `pump`'s time and byte budget. A
question sent inside a frame is answered late; the 150 ms limits that.

**Test.** A script that clears the screen, sleeps 100 ms and draws, inside a
frame: no screenshot may show the empty screen. Then one that never ends its
frame. Real programs: Neovim, Zellij.

## 3. Kitty keyboard protocol

**Problem.** The old encoding can't tell Ctrl+I from Tab, or Shift+Enter from
Enter.

**Spec.** [Keyboard protocol](https://sw.kovidgoyal.net/kitty/keyboard-protocol/).
Read it in full first; the exceptions matter.

**Sequences** (the final `u` with no prefix is already "restore cursor" and
stays so)

| From the program | Meaning |
|---|---|
| `ESC[?u` | which flags are on? Answer `ESC[?<flags>u` |
| `ESC[=<flags>;<mode>u` | set: mode 1 exactly these, 2 add, 3 remove |
| `ESC[><flags>u` | push |
| `ESC[<<n>u` | pop n (default 1) |

Flags: 1 disambiguate, 2 press / repeat / release, 4 alternate keys, 8 every
key as a sequence, 16 the text too. Implement all five; the spec asks for it.

**Do**
1. **State** in `Screen.zig`: one stack for the main screen and one for the
   alternate screen, at most 16 entries, the oldest dropped when full. Popping
   more than there is turns all flags off.
2. **Encoder**: a new pure file, `src/core/kitty_keys.zig`. In: key, shifted
   key, US-layout key, modifiers, press / repeat / release, text, flags. Out:
   the bytes. Test it against a table built from the spec.
3. **Use it** in `App.onKey`, at the start of the "A running window has focus"
   part, only when the window's flags aren't 0. Otherwise the code there today
   runs unchanged (`metaBytes`, `fnKeyBytes`, `altKeyBytes`, `modKeyBytes`,
   `jobKeyBytes`).
4. **Releases and repeats.** `SDL_EVENT_KEY_UP` is used only for modifier keys
   today. Send a release only for a key whose press went to the program.
5. **Text.** SDL sends a key event and then a text event. Once the key was sent
   as a sequence, drop its text (`drop_text`); with flag 16 the text has to be
   waited for (`App.flushKey` already pairs the two for extensions). A picked
   emoji or an input method's text has no key: with flag 8 off send it as
   plain text, with 8 and 16 on use key number 0.

**Watch out**
- gtty's own shortcuts come first: all ⌘ keys, Ctrl+Shift+letter on Linux,
  F11, Ctrl+Tab.
- With flag 1 on, Enter, Tab and Backspace still send their old bytes, so a
  user can type `reset` after a crash.
- With flag 1 on, Ctrl+C arrives as `ESC[99;5u`, not as an interrupt. That is
  right.
- macOS: ⌥ is Alt only when `option-as-meta` is on; otherwise ⌥ types å.
- `editKey` (editing the line at a shell's prompt) must keep working.
- **Sync typing** copies bytes from the source to the other windows
  (`syncMirror`), whose programs may have other flags. Encode the key again for
  each window instead of copying the bytes.

**Test.** Extend `test/keys-read.sh` with a mode that turns flags on and prints
what arrives; a new `test/keys-kitty.gt`. Real programs: `kitten show-key -m
kitty`, and Neovim with different mappings for `<C-i>` and `<Tab>`. Kill the
program with flags on, then type in the shell: it must work.

## 4. Whole emoji (mode 2027)

**Done 2026-12-10.** What it does is in `CLAUDE.md` ("Whole characters").

**Problem.** 👨‍👩‍👧 takes 6 cells and 👍🏽 takes 4; both should take 2. ❤️ takes 1
and should take 2.

**Spec.** [Terminal Unicode Core](https://github.com/contour-terminal/terminal-unicode-core),
still marked alpha. Check which programs turn it on before starting; if it's
only a few, do task 5 first.

**Only when asked** (`ESC[?2027h`). zsh and bash count widths the old way, so
always on would put their cursor in the wrong place. Answer the mode question
from task 2.

**Decision first: drawing on Linux.** A joined emoji needs text shaping, and
the release builds have no HarfBuzz. A development build on a Mac does (from
Homebrew), so **test with `-Dbundled-sdl`**, or it will look done when it isn't.
- macOS: draw the cluster with CoreText (`src/sys/`). No new dependency.
- Linux, recommended: load `libharfbuzz` at run time if it is installed, as
  gtty does with other libraries, else draw the first emoji only.
- Linux, the other way: add HarfBuzz to the build. That means a new dependency
  in `build.zig.zon`, `.github/deps.toml` and `THIRD_PARTY.md`.

**Do**
1. Generate a table for Unicode's grapheme rules (UAX #29) next to
   `wcwidth.zig`, from the same Unicode version (16). Run Unicode's own
   `GraphemeBreakTest.txt` in the unit tests.
2. In `Screen.put`, with the mode on: a character that continues the cluster
   goes into the cell before it through `withMark`, and takes no cells. This is
   for skin tones, what follows a ZWJ, the second half of a flag, and U+20E3.
3. U+FE0F makes a one-cell character two cells wide. In the last column it has
   to move to the next row, as a wide character does.
4. Join only with the character printed just before, with no cursor movement in
   between.
5. Raise `max_marks` (8): a family with skin tones is longer.
6. `Gfx`: draw the cell's whole cluster, cached by cluster.

**Watch out.** A cell's `extra` then also holds characters that aren't
zero-width. Check everything that reads `marksOf`: drawing, copy, find, reflow,
`lineChars`. With the mode off, nothing may change.

**Test.** `test/clusters.gt`: 👨‍👩‍👧 👍🏽 🇮🇱 ❤️ 1️⃣ with the mode on and off, at the
right edge, after a resize, and copied (the copy must equal what was printed).

## 5. Images (kitty graphics protocol)

**Problem.** Image data is dropped without a word (`ESC _` goes to the `.str`
state).

**Spec.** [Graphics protocol](https://sw.kovidgoyal.net/kitty/graphics-protocol/).
Not planned: animation, and placements relative to another one.

**Decisions first**
- Memory per window. Suggested: 128 MB of decoded pixels; the oldest images not
  on screen go first.
- A setting to turn images off. Suggested: yes, on by default.

Each step can be merged alone.

**Step A: show an image**
1. A parser state for `ESC _ G … ESC \`, with a limit. Data comes base64 in
   pieces of up to 4096 bytes (`m=1` more to come, `m=0` last).
2. Formats: PNG (`f=100`), RGB (24), RGBA (32), and zlib (`o=z`). SDL 3.4 reads
   PNG itself (`SDL_LoadPNG_IO`), so no new dependency. Check width × height
   against the limit before allocating.
3. Actions: `t` send, `T` send and show, `p` show, `d` delete, `q` question.
   Answer `ESC _ G i=<id>;OK ESC \` or an error, unless `q=1` / `q=2`. Until
   step D, answer file and shared-memory transfers with an error so programs
   send the data directly.
4. Tell programs the cell size in pixels: set `ws_xpixel` / `ws_ypixel` where
   `TIOCSWINSZ` is called in `src/sys/gtty_pty.c` (not set today), and answer
   `ESC[14t`, `ESC[16t` and `ESC[18t`.
5. Keep the images in a new `src/core/Images.zig`, pixels only. Textures belong
   to the drawing side. `drawPane` draws them, so grid copies show them too.

**Step B: images move with the text**
Tie each placement to a logical line (`Screen.TextPos`), so it scrolls, survives
trimming and follows a reflow. The alternate screen has its own images. Clearing
the screen removes the ones on it. This is what many terminals get wrong.

**Step C: placeholders** (images inside tmux and Neovim)
U+10EEEE is ordinary text that stands for one cell of an image: the text color
is the image's id, the accents on it give row and column. The spec's rules for
left-out accents must be followed exactly. Placement ids come in the underline
color, which gtty reads and drops today.

**Step D: files and shared memory** (`t=f`, `t=t`, `t=s`)
Security matters most here:
- Regular files only, checked before opening; nothing in `/proc`, `/sys`,
  `/dev`.
- One identical error for every failure, so a program can't find out which files
  exist.
- Delete a temporary file only in a known temporary folder and only when its
  path contains `tty-graphics-protocol`.
- In an ssh or mosh window refuse all three: the path is on the other machine.

**Watch out**
- A window moved to another gtty replays its log: show the images, but don't
  answer the program again or open files again.
- Image bytes go into the log too, so logs can get big. Copy must leave them out.

**Test.** `test/images.gt` with a small PNG made for it. Real programs: `kitten
icat`, `yazi`, and for step C an image inside tmux. Test scrolling, resizing,
the job grid, maximize and clearing the screen.

## 6. Checks and leftovers

**By hand, before the next release**
- [ ] Mac: press ⌃⌘Space in a shell and pick an emoji. It must appear at the
      cursor. A script can't click the picker.
- [ ] Mac: the same in the find box and in the gtty prompt.
- [ ] Linux desktop (GNOME, KDE): Ctrl+. starts the picker; a copied emoji
      pastes.
- [ ] Linux desktop: whole emoji in Neovim (so far only the pictures of
      `--self-test` in a VM without a screen).
- [ ] Linux: `gtty --self-test`, and look at the accents, links and find.

**README animations**
`env.webp`, `copy.webp` and `files.webp` show the old right-click menu. Once the
menu is final for the release: correct the clicks in `docs/demo/env.gt` (its row
moved), check `copy.gt` and `files.gt`, then run `docs/demo/make.sh env copy
files`. Record to a scratch folder first (`GTTY_DEMO_OUT`) and look at the
frames. Recording overwrites the clipboard.

**Release timing**
The README already describes features that are only on this branch, so it should
reach `main` close to the release.

## Starting a task

In a new session, on the branch for it:

> Read docs/terminal-todo.md and do task 2. Follow "For every task".
