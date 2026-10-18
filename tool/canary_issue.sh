#!/usr/bin/env bash
# The beta canary's issue: one, kept open while the canary is red.
#
#   tool/canary_issue.sh <result> [<flutter>]
#
# <result> is the canary job's (`success`, `failure`, `cancelled`, ...),
# <flutter> the beta it ran on. Red with no issue open opens one; red with
# one open adds a comment to it, so a beta that stays broken for a month is
# one thread of four weeks rather than four issues; green with one open
# closes it, saying which beta fixed it. Anything else changes nothing: a
# cancelled run said nothing about Flutter.
#
# The issue is found by its exact title among the open ones, not through
# search, which lags behind an issue created a minute ago. `RUN_URL` is the
# run to point at; `GH` stands in for `gh` in tests.
set -euo pipefail

[ $# -ge 1 ] || { echo "usage: tool/canary_issue.sh <result> [<flutter>]" >&2; exit 2; }
result=$1
flutter=${2:-beta}
run=${RUN_URL:-}
gh=${GH:-gh}
title='The Flutter beta canary is red'

open=$("$gh" issue list --state open --limit 200 --json number,title \
  --jq "map(select(.title == \"$title\")) | first | .number // empty")

case "$result" in
  failure)
    body="Analysis or a plain-Dart suite failed on Flutter $flutter (\`tool/ci.sh --fast\`).
$run

The next stable is cut from this channel. Either flutter3d changes before it
ships, or SUPPORT says what it does not support yet."
    if [ -n "$open" ]; then
      "$gh" issue comment "$open" --body "Still red on Flutter $flutter: $run"
      echo "canary red: commented on #$open"
    else
      "$gh" issue create --title "$title" --body "$body"
      echo "canary red: opened an issue"
    fi
    ;;
  success)
    if [ -n "$open" ]; then
      "$gh" issue close "$open" --comment "Green again on Flutter $flutter: $run"
      echo "canary green: closed #$open"
    else
      echo "canary green: nothing open"
    fi
    ;;
  *) echo "canary $result: no issue changed" ;;
esac
