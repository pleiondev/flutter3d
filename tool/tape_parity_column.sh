#!/usr/bin/env bash
# One column of the C core's parity table, from one run of the tapes.
#
#   tool/tape_parity_column.sh <digests> <column>
#
# <digests> is a `build/tape_parity/<target>.txt` that
# `packages/flutter3d_physics_native/tool/digest_platforms.sh tapes` keeps,
# one line `parity racing 100 419317c5` per digest. Each is held to the
# table's reference column in `doc/parity/c-core.md`, the Mac's, and the
# column comes out on stdout spelled as the table spells it: "=" where the
# digest agrees, the digest where it does not, "missing" where the run never
# reached that step. Exit 1 unless every row agrees and the run printed no
# row the table lacks.
#
# The table is the reference, rather than a file beside it, so the numbers a
# reader sees and the numbers CI compares against are one set: a change that
# moves the digests turns this red until somebody plays the tapes on the Mac
# again and writes the new column.
#
# `.github/workflows/tape_parity.yml` runs it on GitHub's Linux x64 and
# Windows MSVC x64 runners and keeps the column as an artefact, which is how
# those two columns of the table get filled.
set -euo pipefail

#
#   tool/tape_parity_column.sh <digests> <column> doc/parity/versioned-tapes.md
#
# holds another table's reference column instead: the versioned tapes',
# whose digests `digest_platforms.sh versioned` keeps in
# `build/tape_parity/versioned-<target>.txt`. Any tape a row names is read;
# c-core.md names the racing and shooter tapes and nothing else.
[ $# -eq 2 ] || [ $# -eq 3 ] || { echo "usage: tool/tape_parity_column.sh <digests> <column> [<table>]" >&2; exit 2; }
[ -f "$1" ] || { echo "no such file: $1" >&2; exit 2; }
[ $# -eq 2 ] || [ -f "$3" ] || { echo "no such table: $3" >&2; exit 2; }
digests="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
table=${3:+"$(cd "$(dirname "$3")" && pwd)/$(basename "$3")"}
cd "$(dirname "$0")/.."
table=${table:-doc/parity/c-core.md}

# The table's rows are `| racing, 1 000 | \`de0f4cdf\` | ...`: the tape and
# the step in the first cell, with a space in the thousands, and the Mac's
# digest in the second. A carriage return is dropped wherever it comes from:
# a Windows checkout can hand either file over with one.
awk -F'|' -v column="$2" -v table="$table" '
  function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
  FNR == NR {
    if (NF >= 4 && $2 ~ /^ [a-z][a-z_]*, / && $3 ~ /`[0-9a-f]+`/) {
      cell = trim($2)
      tape = substr(cell, 1, index(cell, ",") - 1)
      step = substr(cell, index(cell, ",") + 1)
      gsub(/ /, "", step)
      key = tape " " step
      rows[++count] = key
      name[key] = cell
      want[key] = trim($3)
      gsub(/`/, "", want[key])
    }
    next
  }
  {
    sub(/\r$/, "")
    split($0, word, " ")
    if (word[1] == "parity" && word[4] ~ /^[0-9a-f]+$/) {
      got[word[2] " " word[3]] = word[4]
      unread[word[2] " " word[3]] = 1
    }
  }
  END {
    if (count == 0) {
      print table " has no reference column to compare with" > "/dev/stderr"
      exit 2
    }
    print "| Tape, step | macOS clang/ARM64 | " column " |"
    print "|---|---|---|"
    for (i = 1; i <= count; i++) {
      key = rows[i]
      if (!(key in got)) cell = "missing"
      else if (got[key] == want[key]) cell = "="
      else cell = "`" got[key] "`"
      if (cell != "=") bad++
      delete unread[key]
      print "| " name[key] " | `" want[key] "` | " cell " |"
    }
    for (key in unread) {
      print column ": the run has " key " and the table does not" > "/dev/stderr"
      bad++
    }
    if (bad) printf "%s: %d of %d rows differ from the reference column\n", column, bad, count > "/dev/stderr"
    else printf "%s: all %d digests equal the reference column\n", column, count > "/dev/stderr"
    exit bad ? 1 : 0
  }
' "$table" "$digests"
