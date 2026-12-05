#!/usr/bin/env bash
# **The night on this Mac, and the forge's beside it.** One run a night from
# launchd at 03:00, and a settle every six hours between them:
#
#   tool/nightly.sh run --branch R3       the night (in its own worktree)
#   tool/nightly.sh run --branch R3 --dry-run
#                                         what it would run, run none
#   tool/nightly.sh settle                read the forge's verdicts, write
#                                         the badge
#
# **What a night is.** Two halves, and it is green only when both are:
#
#   here     tool/ci.sh whole, the release gate; frame pacing through
#            Impeller on this Mac (`tool/pacing.sh --label nightly-macos`,
#            no frame over 50 ms); and the three demos on the Galaxy A55
#            held to p99 ≤ 33.3 ms when A55_DEVICE_ID names an attached
#            phone
#   forge    a pipeline run on the same branch, started here once the local
#            half is done (`git refchain pipeline run --ref <branch>`): the
#            forge has no schedule, and started at 03:00 its `gpu` job would
#            take this Mac's GPU while the local half still had it. Its
#            `check` stage runs the Impeller goldens, the conformance harness
#            and the sample plugin on this Mac's runner, which is why the
#            local half does not run them a second time
#
# The forge's run takes hours, so the night is written to the ledger as
# running and `settle` turns it into a verdict when the forge has one.
#
# **The branch is an argument**, because the tree that matters moves: the
# integration branch (R3 for rc.3) until it merges, main after. The run
# resets the worktree it is in to that branch's head, which is why it only
# runs in the one NIGHTLY_WORKTREE names (a worktree of its own, never the
# one somebody works in), and then hands over to that tree's own copy of
# this script, so a change to the night lands with the branch it is for.
#
# **The ledger** is `$NIGHTLY_STATE/nights.json`, newest first, each night in
# the shape `gh run list --json status,conclusion,createdAt,updatedAt`
# prints plus what it ran (`branch`, `commit`, `local`, `forge`), so
# tool/nightly_badge.sh counts it as it counts GitHub's runs. The badge is
# written to `$NIGHTLY_STATE/nightly.json` and each night's logs to
# `$NIGHTLY_STATE/logs/<when>/`.
#
#   NIGHTLY_STATE          where the ledger, the badge and the logs live
#                          (required)
#   NIGHTLY_WORKTREE       the worktree `run` may reset (required for run)
#   NIGHTLY_FORGE_REMOTE   the forge's remote, `refchain` by default
#   NIGHTLY_FORGE          a program standing in for `git refchain`;
#                          tests set it to a script
#   NIGHTLY_NOW            seconds since the epoch, for tests
#   A55_DEVICE_ID          the phone's serial; unset, the A55 is not run
set -euo pipefail
{
cd "$(dirname "$0")/.."

die() {
  echo "nightly: $*" >&2
  exit 2
}

command -v jq >/dev/null || die "needs jq"
STATE="${NIGHTLY_STATE:?NIGHTLY_STATE names the directory for the ledger, the badge and the logs}"
REMOTE="${NIGHTLY_FORGE_REMOTE:-refchain}"
if [[ -n "${NIGHTLY_FORGE:-}" ]]; then FORGE=("$NIGHTLY_FORGE"); else FORGE=(git refchain); fi
LEDGER="$STATE/nights.json"
DEMOS=(shooter platformer racing)

now() { echo "${NIGHTLY_NOW:-$(date +%s)}"; }
# Through jq rather than `date`, whose `-r` is seconds on a Mac and a file
# on Linux, where the suite runs this.
iso() { jq -nr --argjson t "$1" '$t | todate'; }

# ledger JQ [ARG…]: the ledger rewritten through a jq program, in place.
ledger() {
  local program="$1"
  shift
  mkdir -p "$STATE"
  [[ -f "$LEDGER" ]] || echo '[]' >"$LEDGER"
  jq "$@" "$program" "$LEDGER" >"$LEDGER.partial"
  mv "$LEDGER.partial" "$LEDGER"
}

# One night or one settle at a time. A lock whose owner is gone (a reboot in
# the middle of a night) is taken over rather than holding every night after.
lock() {
  mkdir -p "$STATE"
  if ! mkdir "$STATE/lock" 2>/dev/null; then
    local owner
    owner="$(cat "$STATE/lock/pid" 2>/dev/null || true)"
    if [[ -n "$owner" ]] && kill -0 "$owner" 2>/dev/null; then
      echo "nightly: another run holds $STATE/lock (pid $owner)" >&2
      exit 0
    fi
  fi
  echo $$ >"$STATE/lock/pid"
  trap 'rm -rf "$STATE/lock"' EXIT
}

# settle: each running night whose forge run has finished gets its verdict,
# a night whose local half never finished is red, and the badge is written.
settle() {
  local numbers number status
  [[ -f "$LEDGER" ]] || echo '[]' >"$LEDGER"
  numbers="$(jq -r '.[] | select(.status == "in_progress" and .forge.number != null) | .forge.number' "$LEDGER")"
  for number in $numbers; do
    if ! status="$("${FORGE[@]}" pipeline view "$number" --remote "$REMOTE" --json | jq -r '.status // empty')"; then
      echo "nightly: the forge did not answer for pipeline #$number; left running" >&2
      continue
    fi
    case "$status" in
      success | failure | aborted | canceled | cancelled)
        ledger '
          map(if .forge.number == $n and .status == "in_progress" then
                .forge.status = $s
                | .status = "completed"
                | .updatedAt = $at
                | .conclusion = (if .local == "success" and $s == "success" then "success" else "failure" end)
              else . end)' \
          --argjson n "$number" --arg s "$status" --arg at "$(iso "$(now)")"
        ;;
    esac
  done
  # Twenty hours with no local verdict is a run that died: a reboot, a
  # killed shell. Red, because a night nobody finished earned nothing.
  ledger '
    map(if .status == "in_progress" and .local == null
           and ($now - (.createdAt | fromdateiso8601)) >= 20 * 3600 then
          .status = "completed" | .conclusion = "failure" | .local = "unfinished"
        else . end)' --argjson now "$(now)"
  NIGHTLY_NOW="$(now)" tool/nightly_badge.sh <"$LEDGER" >"$STATE/nightly.json"
  cat "$STATE/nightly.json"
}

# The local half's steps, as `name<TAB>command`.
steps() {
  printf '%s\t%s\n' ci 'tool/ci.sh'
  printf '%s\t%s\n' pacing-macos 'tool/pacing.sh --label nightly-macos'
  if [[ -n "${A55_DEVICE_ID:-}" ]]; then
    local demo
    for demo in "${DEMOS[@]}"; do
      printf '%s\t%s\n' "a55-$demo" "tool/pacing.sh --demo $demo -d $A55_DEVICE_ID --label nightly-a55-$demo --fail-on p99=33.3"
    done
  fi
}

# night BRANCH COMMIT: the night itself, in the tree already at COMMIT.
night() {
  local branch="$1" commit="$2" started logs here=success name command out number forge
  started="$(now)"
  logs="$STATE/logs/$(jq -nr --argjson t "$started" '$t | strftime("%Y%m%dT%H%M%SZ")')"
  mkdir -p "$logs"
  ledger '[{status: "in_progress", conclusion: "", createdAt: $at, updatedAt: $at,
            branch: $b, commit: $c, local: null, forge: null}] + . | .[:60]' \
    --arg at "$(iso "$started")" --arg b "$branch" --arg c "$commit"

  # **The night waits for a quiet Mac.** Its suites carry minute-long
  # timeouts and its benchmarks and pacing a budget in milliseconds, and the
  # Mac is shared with every other session's builds: the 17 November night
  # failed nine tests on timeouts and every pacing pass on 50 ms spikes with
  # nothing wrong in the code. Opt-in (`NIGHTLY_HOSTSCORE_GATE=1`, set by the
  # launchd job) so a suite that runs this script does not wait on the host.
  if [[ "${NIGHTLY_HOSTSCORE_GATE:-}" == 1 ]] && command -v hostscore >/dev/null; then
    hostscore gate --build --cpu 6 --mem 8G --wait --timeout "${NIGHTLY_GATE_SECONDS:-7200}" ||
      echo "── host: still busy after the wait; the night runs anyway"
  fi

  # Every step runs whatever the one before it said: a red suite says
  # nothing about whether pacing held, and a night that stops at its first
  # failure answers one question out of several.
  while IFS=$'\t' read -r name command; do
    echo "── $name: $command"
    if bash -c "$command" >"$logs/$name.log" 2>&1 </dev/null; then
      echo "   passed"
    else
      echo "   FAILED, $logs/$name.log"
      here=failure
    fi
  done < <(steps)
  cp doc/pacing/nightly-*.md "$logs/" 2>/dev/null || true

  if out="$("${FORGE[@]}" pipeline run --ref "$branch" --remote "$REMOTE" --json 2>&1)" &&
    number="$(jq -er '.number' <<<"$out" 2>/dev/null)"; then
    forge="$(jq -c '{number: .number, commit: .commit, status: "running"}' <<<"$out")"
    echo "── forge: pipeline #$number on $branch"
  else
    # No forge run is no night: the decision counts both halves.
    forge="$(jq -nc --arg e "$out" '{number: null, status: "not started", error: $e}')"
    echo "── forge: not started: $out"
  fi
  ledger '
    map(if .createdAt == $at and .status == "in_progress" then
          .local = $l | .forge = $f | .updatedAt = $now
          | if $f.number == null then .status = "completed" | .conclusion = "failure" else . end
        else . end)' \
    --arg at "$(iso "$started")" --arg l "$here" --argjson f "$forge" --arg now "$(iso "$(now)")"
  settle
}

# run [--branch B] [--dry-run]: reset this worktree to B and hand over to
# B's own copy of the script.
run() {
  local branch=main dry=false commit
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --branch) branch="${2:?--branch needs a name}"; shift 2 ;;
      --dry-run) dry=true; shift ;;
      *) die "unknown option: $1" ;;
    esac
  done
  commit="$(git rev-parse --verify --quiet "$branch^{commit}")" || die "no branch $branch here"
  if [[ "$dry" == true ]]; then
    echo "branch $branch at $commit"
    steps | while IFS=$'\t' read -r name command; do echo "── $name: $command"; done
    local demo
    for demo in "${DEMOS[@]}"; do
      tool/pacing.sh --demo "$demo" -d A55 --fail-on p99=33.3 --dry-run >/dev/null ||
        die "the pacing of $demo does not resolve"
    done
    echo "── forge: ${FORGE[*]} pipeline run --ref $branch --remote $REMOTE"
    "${FORGE[@]}" pipeline list --ref "$branch" --remote "$REMOTE" --json |
      jq -r --arg b "$branch" 'if .commit == null then "   the forge has no branch \($b): push it there first"
        else "   the forge has \($b) at \(.commit); \(.definition_error // "its ci.yml reads")" end'
    return 0
  fi
  [[ "$(git rev-parse --show-toplevel)" == "${NIGHTLY_WORKTREE:-}" ]] ||
    die "run resets its worktree, so it runs only in the one NIGHTLY_WORKTREE names"
  lock
  git checkout -q --force --detach "$commit"
  git clean -fdq
  # **The hook runners' kernels are forgotten every night.** `git clean`
  # keeps ignored files, so `.dart_tool/hooks_runner` survives from whatever
  # SDK last built here (or from the worktree this one was cloned from), and
  # a kernel from another SDK fails every native-asset build with "Invalid
  # SDK hash". The first night lost every suite to it.
  find . -type d -name hooks_runner -path '*/.dart_tool/*' -prune -exec rm -rf {} +
  # The compiled bundles are ignored files too, older than the commit just
  # checked out, and ci.sh's structure step (which runs before its own
  # shader steps) holds a bundle to be no older than its sources.
  (cd packages/flutter3d_impeller && dart run bin/build_shader_bundle.dart >/dev/null) ||
    die "the engine's shader bundle does not build at $commit"
  (cd packages/flutter3d/example && ./tool/build_shaders.sh >/dev/null) ||
    die "the example's shader bundles do not build at $commit"
  [[ -f tool/nightly.sh ]] || die "$branch has no tool/nightly.sh"
  # The lock passes to the night: the same pid, so `exec` keeps it held.
  trap - EXIT
  exec env NIGHTLY_LOCKED=1 tool/nightly.sh _night "$branch" "$commit"
}

case "${1:-}" in
  run) shift; run "$@" ;;
  settle) lock; settle ;;
  _night)
    [[ -n "${NIGHTLY_LOCKED:-}" ]] || die "_night is run's, not a command"
    trap 'rm -rf "$STATE/lock"' EXIT
    night "$2" "$3"
    ;;
  *) die "usage: tool/nightly.sh run [--branch B] [--dry-run] | settle" ;;
esac
exit
}
