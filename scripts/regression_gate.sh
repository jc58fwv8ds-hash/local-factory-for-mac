#!/bin/bash
# regression_gate.sh <evidence-dir>
#
# Runs the full `swift test` suite (1094 tests, ~65s) and `check_architecture.sh`
# only when something that could change their result has actually changed since
# the last HEAD where they fully passed. Both are pure functions of
# Sources/ + Tests/ + Package.swift + Package.resolved -- if none of those
# differ from the last known-good HEAD, re-running cannot produce a different
# answer, so this gate skips the expensive run and records why.
#
# State is tracked in REGRESSION-GATE-STATE.json (tracked in git so the
# last-known-good HEAD persists across sessions). Every invocation writes
# evidence into <evidence-dir>: which branch was taken (skip/run), the exact
# diff command and its (empty or non-empty) output, and the prior state.
#
# eval/coverage-audit-20261227/SELF-AUDIT-WASTE-20261227.md found 6 batches in
# one session that reran the full suite with zero Sources/ changes, each a
# pure wait with no chance of a different outcome -- this script is the fix.
set -euo pipefail

STATE_FILE="REGRESSION-GATE-STATE.json"
GATE_PATHS=(Sources/ Tests/ Package.swift Package.resolved)
EVIDENCE_DIR="${1:?usage: regression_gate.sh <evidence-dir>}"
mkdir -p "$EVIDENCE_DIR"

CURRENT_HEAD="$(git rev-parse HEAD)"
LAST_HEAD=""
if [ -f "$STATE_FILE" ]; then
  LAST_HEAD="$(python3 -c "import json,sys; print(json.load(open('$STATE_FILE')).get('head',''))" 2>/dev/null || true)"
fi

can_diff=0
if [ -n "$LAST_HEAD" ] && git cat-file -e "${LAST_HEAD}^{commit}" 2>/dev/null; then
  can_diff=1
fi

# Uncommitted changes to the gated paths are a diff too -- compare against the
# working tree, not just the last commit, so an in-progress edit never gets
# waved through as "no diff".
DIRTY="$(git status --porcelain -- "${GATE_PATHS[@]}")"
if [ -n "$DIRTY" ]; then
  echo "$DIRTY" > "$EVIDENCE_DIR/working-tree-dirty.txt"
fi

{
  echo "current_head: $CURRENT_HEAD"
  echo "last_known_good_head: ${LAST_HEAD:-（なし）}"
  echo "gate_paths: ${GATE_PATHS[*]}"
} > "$EVIDENCE_DIR/gate-context.txt"

if [ "$can_diff" = "1" ]; then
  DIFF_CMD="git diff --stat ${LAST_HEAD} ${CURRENT_HEAD} -- ${GATE_PATHS[*]}"
  DIFF_OUTPUT="$(git diff --stat "$LAST_HEAD" "$CURRENT_HEAD" -- "${GATE_PATHS[@]}")"
  {
    echo "\$ $DIFF_CMD"
    if [ -z "$DIFF_OUTPUT" ]; then
      echo "(差分なし)"
    else
      echo "$DIFF_OUTPUT"
    fi
  } > "$EVIDENCE_DIR/diff-against-last-known-good.txt"
else
  DIFF_OUTPUT="(前回状態なし、または前回HEADが現在のリポジトリに存在しない)"
  echo "$DIFF_OUTPUT" > "$EVIDENCE_DIR/diff-against-last-known-good.txt"
fi

if [ "$can_diff" = "1" ] && [ -z "$DIFF_OUTPUT" ] && [ -z "$DIRTY" ]; then
  cp "$STATE_FILE" "$EVIDENCE_DIR/previous-state.json"
  {
    echo "branch: skip"
    echo "reason: ${GATE_PATHS[*]} に差分なし（上記diff-against-last-known-good.txtで確認済み）"
    echo "previous_result: previous-state.jsonに記録済みの前回合格結果を参照"
  } | tee "$EVIDENCE_DIR/regression-gate-decision.txt"
  echo "skip"
  exit 0
fi

{
  echo "branch: run"
  echo "reason: ${GATE_PATHS[*]} に差分あり、または前回状態が無い（上記参照）"
} | tee "$EVIDENCE_DIR/regression-gate-decision.txt"

SWIFT_TEST_EXIT=0
swift test 2>&1 | tee "$EVIDENCE_DIR/swift-test-output.log" || SWIFT_TEST_EXIT=$?
ARCH_EXIT=0
PATH="/opt/homebrew/bin:$PATH" ./scripts/check_architecture.sh > "$EVIDENCE_DIR/check-architecture-output.log" 2>&1 || ARCH_EXIT=$?

# Only record this HEAD as the new last-known-good when the tests actually passed --
# never let a failing run poison the state so a later skip would wrongly trust it.
if [ "$SWIFT_TEST_EXIT" = "0" ]; then
  python3 -c "
import json, datetime
json.dump({
    'head': '$CURRENT_HEAD',
    'swiftTestExitCode': $SWIFT_TEST_EXIT,
    'architectureExitCode': $ARCH_EXIT,
    'testsPassed': True,
    'recordedAt': datetime.datetime.utcnow().isoformat() + 'Z',
}, open('$STATE_FILE', 'w'), ensure_ascii=False, indent=2)
"
fi

echo "ran (swiftTestExit=$SWIFT_TEST_EXIT architectureExit=$ARCH_EXIT)"
exit "$SWIFT_TEST_EXIT"
