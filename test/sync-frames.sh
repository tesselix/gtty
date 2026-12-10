#!/bin/bash
# SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
# SPDX-License-Identifier: GPL-3.0-or-later
# Redraws that take 100 ms each, for test/sync-frames.gt:
#   ask      is mode 2026 known? Prints the answer.
#   frames   clears, waits, draws, inside frames (mode 2026), 10 times
#   bare     the same without the mode (what a half-drawn frame looks like)
#   never    starts a frame and never ends it
on=$'\033[?2026h' off=$'\033[?2026l'
case ${1:-frames} in
ask)
    printf '\033[?2026$p\033[c'
    IFS= read -rs -d c -t 3 r
    printf 'answer: %q\n' "$r"
    ;;
frames | bare)
    [ "$1" = bare ] && on='' off=''
    for i in 1 2 3 4 5 6 7 8 9 10; do
        printf '%s\033[2J\033[H' "$on"
        sleep 0.1
        for row in 1 2 3 4 5 6 7 8; do printf 'frame %s row %s ################\r\n' "$i" "$row"; done
        printf '%s' "$off"
        sleep 0.05
    done
    ;;
never)
    printf '%sthis frame never ends\n' "$on"
    sleep 2
    ;;
esac
