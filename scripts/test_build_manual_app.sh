#!/bin/bash
# Behavioral test for scripts/build_manual_app.sh (2026-12-28, see
# eval/coverage-audit-20261227/DAILY-USE-APP-CRASH-FIX-AND-GUI-ACCESS-BLOCKER-20261228.md).
# Does not touch any running Harness process, does not launch anything, and assembles only
# into scratch paths under /tmp -- never overwrites outputs/Harness-manual-main-ba5469d.app
# (the live, running daily-use build) or any other tracked outputs/ build.
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"

fail() { echo "FAIL: $1" >&2; exit 1; }

SCRATCH_APP="/tmp/build-manual-app-test-$$.app"
trap 'rm -rf "$SCRATCH_APP"' EXIT

# 1. A real assembly must succeed and produce a verifiable bundle match.
bash scripts/build_manual_app.sh "$SCRATCH_APP" || fail "assembly should have succeeded"
[ -x "$SCRATCH_APP/Contents/MacOS/Harness" ] || fail "executable missing after assembly"
[ -d "$SCRATCH_APP/Contents/Resources/Harness_HarnessApp.bundle" ] || fail "resource bundle missing after assembly"
echo "PASS: a real assembly produces an executable and its resource bundle(s)"

# 2. --verify-only on the just-assembled app must pass.
bash scripts/build_manual_app.sh "$SCRATCH_APP" --verify-only || fail "--verify-only should pass on a correct assembly"
echo "PASS: --verify-only passes on a correct assembly"

# 3. Removing the resource bundle (simulating the 2026-12-28 crash's root cause) must make
#    --verify-only fail loudly, not silently pass.
rm -rf "$SCRATCH_APP/Contents/Resources/Harness_HarnessApp.bundle"
if bash scripts/build_manual_app.sh "$SCRATCH_APP" --verify-only 2>/tmp/build-manual-app-test-stderr-$$; then
  fail "--verify-only should have failed once the resource bundle was removed"
fi
grep -q "resource bundle mismatch" "/tmp/build-manual-app-test-stderr-$$" || fail "failure message should name the bundle mismatch"
rm -f "/tmp/build-manual-app-test-stderr-$$"
echo "PASS: --verify-only fails loudly when a resource bundle is missing (the exact 2026-12-28 regression)"

echo "ALL PASS"
