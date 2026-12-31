#!/usr/bin/env bash
# The nightly's badge: the runs `gh run list` prints, in; a shields.io
# endpoint document, out.
#
#   gh run list --workflow nightly.yml --limit 20 \
#     --json status,conclusion,createdAt,updatedAt | tool/nightly_badge.sh --hosted
#   tool/nightly_badge.sh < nights.json
#
# **`--hosted` is GitHub's half, and earns no nights.** It has no GPU and no
# phone in it, so its badge names Linux, says "no GPU" and gives no count: a
# green that read "3 of 7 nights" there would be a gate passed by a machine
# that never drew on Metal.
#
# **Stale after 48 hours with no run**, whatever the last one said. The
# nightly runs on one machine in somebody's room, and when that machine is
# off a badge that kept the last green would be a green nobody earned for
# days. Two nights missed is the line: one can be a reboot.
#
# Without it, green says how many green nights in a row against the seven
# 1.0.0 waits for: "4 of 7 nights for 1.0.0", then the bare count. A run
# still going is neither a night nor a reason to be stale.
#
# Two callers hand it runs in that one shape: `.github/workflows/
# nightly-badge.yml`, from `gh run list`, after every nightly and every six
# hours between them, so the badge turns stale without a run to trigger it;
# and `tool/nightly.sh settle` on the Mac, from its own ledger of nights,
# where a night is the local run and the forge's pipeline together.
# `NIGHTLY_NOW` (seconds since the epoch) stands in for the clock in tests.
set -euo pipefail

command -v jq >/dev/null || { echo "needs jq" >&2; exit 2; }

hosted=false
case "${1:-}" in
  '') ;;
  --hosted) hosted=true ;;
  *) echo "nightly_badge: unknown option: $1" >&2; exit 2 ;;
esac

jq --compact-output --argjson now "${NIGHTLY_NOW:-$(date +%s)}" --argjson hosted "$hosted" '
  def badge(message; color):
    {schemaVersion: 1, label: (if $hosted then "nightly, Linux" else "nightly" end),
     message: message, color: color};
  (map(select(.status == "completed"))) as $done
  | if length == 0 then badge("never run"; "lightgrey")
    else
      (($now - (map(.createdAt | fromdateiso8601) | max)) / 3600 | floor) as $age
      | if $age >= 48 then
          badge("stale, \($age) h since the last run"; "orange")
        elif ($done | length) == 0 then badge("running"; "lightgrey")
        elif $done[0].conclusion == "success" and $hosted then
          badge("passing, no GPU"; "brightgreen")
        elif $done[0].conclusion == "success" then
          ([$done[] | .conclusion == "success"] | index(false) // length) as $n
          | badge("passing, " + (
              if $n < 7 then "\($n) of 7 nights for 1.0.0"
              else "\($n) nights in a row"
              end); "brightgreen")
        elif $done[0].conclusion == "failure" then badge("failing"; "red")
        else badge($done[0].conclusion; "lightgrey")
        end
    end
'
