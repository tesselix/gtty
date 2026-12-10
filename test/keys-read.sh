#!/bin/sh
# SPDX-FileCopyrightText: 2026 Sagi Forbes Nagar
# SPDX-License-Identifier: GPL-3.0-or-later
# For test/keys.gt: reads the keys until 2 s pass with nothing, prints
# what came (ESC as 033), one od line.
# With a number: first asks for the kitty keyboard protocol with those
# flags (1 + 2 + 4 + 8 + 16) and prints one sequence per line, ESC as ^[.
# `keys-read.sh 5 keep` ends without turning them off, as a killed program.
old=$(stty -g)
stty -icanon -echo -isig min 0 time 20
[ -n "$1" ] && stty -icrnl && printf '\033[>%su' "$1"
if [ -n "$1" ]; then
  got=$(cat | sed "s/$(printf '\033')/\\
^[/g" | tr '\r\t\177' 'RTB')
else
  got=$(cat | od -An -c | tr -d ' \n')
fi
[ -n "$1" ] && [ "$2" != keep ] && printf '\033[<u'
stty "$old"
echo "got: $got"
