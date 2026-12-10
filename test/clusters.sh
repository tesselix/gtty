#!/bin/sh
# SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
# SPDX-License-Identifier: GPL-3.0-or-later
# For test/clusters.gt: whole characters (mode 2027), each followed by "|".
# `clusters.sh` the samples with the mode off, then on; `clusters.sh edge`
# the right edge; `clusters.sh text` only the text that is copied, `plain`
# the same without the mode's sequences;
# `clusters.sh ask` what gtty answers to the mode question.
on='\033[?2027h' off='\033[?2027l'
all='👨‍👩‍👧|👨🏻‍❤️‍💋‍👨🏼|👍🏽|🇮🇱|❤️|❤|1️⃣|🏳️‍🌈|🏴󠁧󠁢󠁥󠁮󠁧󠁿|😀‍🍕|😀|\n'
text='שָׁלוֹם|e\314\201|कि|क्ष|नमस्ते|স্ত্রী|நி|ที่|\341\204\222\341\205\241\341\206\253|ｶﾞ|漢|\n'
case $1 in
edge)
    # The last columns: the emoji moves on whole, ❤ when it becomes ❤️.
    cols=$(stty size | cut -d' ' -f2)
    n=0
    while [ $n -lt 4 ]; do
        fill=$(printf "%$((cols - n))s" '' | tr ' ' '.')
        printf "$on$fill\n\033[A\033[$((cols - n))G❤️👨‍👩‍👧|$off\n"
        n=$((n + 1))
    done
    ;;
text) printf "$on$all$text$off" ;;
plain) printf "$all$text" ;;
ask)
    # Off, then on, then off again by itself: 2, 1.
    old=$(stty -g)
    stty raw -echo min 0 time 5
    printf '\033[?2027$p\033[?2027h\033[?2027$p\033[?2027l'
    got=$(dd bs=64 count=1 2>/dev/null; dd bs=64 count=1 2>/dev/null)
    stty "$old"
    printf '%s\n' "$got" | tr '\033' '^'
    ;;
*)
    printf "off\n$all$text"
    printf "on\n$on$all$text$off"
    ;;
esac
