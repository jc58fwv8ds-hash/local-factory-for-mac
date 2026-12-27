#!/bin/bash
# Behavioral test for scripts/hooks/pre-commit (2026-12-28, see
# eval/coverage-audit-20261227/SELF-AUDIT-REGRESSION-RECURRENCE-20261228.md). Does not
# build Harness or run the real swift test suite -- that is regression_gate.sh's own
# job, already exercised manually in this session's commits. This test only pins the
# hook's own control flow: it must consult whatever regression_gate.sh is on PATH in the
# repo root unconditionally, allow the commit when that exits 0, and block it when that
# exits non-zero. Uses a stub regression_gate.sh so both outcomes are deterministic.
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

setup_fake_repo() {
  local exit_code="$1"
  rm -rf "$WORK/repo"
  mkdir -p "$WORK/repo/scripts" "$WORK/repo/.git/hooks"
  (cd "$WORK/repo" && git init -q && git config user.email t@example.com && git config user.name t)
  cat > "$WORK/repo/scripts/regression_gate.sh" <<EOF
#!/bin/bash
echo "fake regression_gate.sh ran, exiting $exit_code"
exit $exit_code
EOF
  chmod +x "$WORK/repo/scripts/regression_gate.sh"
  cp "$REPO_ROOT/scripts/hooks/pre-commit" "$WORK/repo/.git/hooks/pre-commit"
  chmod +x "$WORK/repo/.git/hooks/pre-commit"
}

fail() { echo "FAIL: $1" >&2; exit 1; }

# 1. Gate passes (exit 0) -> commit must succeed.
setup_fake_repo 0
(cd "$WORK/repo" && echo one > a.txt && git add a.txt && git commit -q -m "first")
(cd "$WORK/repo" && git log --oneline | grep -q first) || fail "commit should have succeeded when the gate exits 0"
echo "PASS: commit allowed when regression_gate.sh exits 0"

# 2. Gate fails (exit 1) -> commit must be blocked.
setup_fake_repo 1
(cd "$WORK/repo" && echo one > a.txt && git add a.txt)
if (cd "$WORK/repo" && git commit -q -m "should be blocked" 2>/tmp/pre-commit-test-stderr); then
  fail "commit should have been blocked when the gate exits 1"
fi
(cd "$WORK/repo" && git log --oneline 2>/dev/null | grep -q "should be blocked") && fail "the blocked commit must not actually land"
echo "PASS: commit blocked when regression_gate.sh exits 1"

# 3. No regression_gate.sh present -> hook allows the commit rather than blocking forever.
rm -rf "$WORK/repo2"
mkdir -p "$WORK/repo2/.git/hooks"
(cd "$WORK/repo2" && git init -q && git config user.email t@example.com && git config user.name t)
cp "$REPO_ROOT/scripts/hooks/pre-commit" "$WORK/repo2/.git/hooks/pre-commit"
chmod +x "$WORK/repo2/.git/hooks/pre-commit"
(cd "$WORK/repo2" && echo one > a.txt && git add a.txt && git commit -q -m "no gate present")
(cd "$WORK/repo2" && git log --oneline | grep -q "no gate present") || fail "commit should proceed when regression_gate.sh itself is missing"
echo "PASS: commit allowed (not silently broken) when regression_gate.sh is absent"

# 4. A gate that rewrites REGRESSION-GATE-STATE.json must have that rewrite folded into
#    the SAME commit, not left for a separate follow-up commit (which would otherwise
#    make the next commit see a stale recorded head and re-run already-tested code --
#    the exact waste this hook exists to prevent, discovered happening to the hook's own
#    bookkeeping during this feature's first real use).
rm -rf "$WORK/repo3"
mkdir -p "$WORK/repo3/scripts" "$WORK/repo3/.git/hooks"
(cd "$WORK/repo3" && git init -q && git config user.email t@example.com && git config user.name t)
cat > "$WORK/repo3/scripts/regression_gate.sh" <<'EOF'
#!/bin/bash
echo '{"head": "'"$(git rev-parse HEAD 2>/dev/null || echo none)"'"}' > REGRESSION-GATE-STATE.json
exit 0
EOF
chmod +x "$WORK/repo3/scripts/regression_gate.sh"
cp "$REPO_ROOT/scripts/hooks/pre-commit" "$WORK/repo3/.git/hooks/pre-commit"
chmod +x "$WORK/repo3/.git/hooks/pre-commit"
(cd "$WORK/repo3" && echo one > a.txt && git add a.txt && git commit -q -m "first")
(cd "$WORK/repo3" && git show --stat HEAD | grep -q "REGRESSION-GATE-STATE.json") \
  || fail "the state-file rewrite must be included in the commit the gate ran for, not left uncommitted"
(cd "$WORK/repo3" && git status --porcelain | grep -q "REGRESSION-GATE-STATE.json") \
  && fail "the state file must not be left dirty after the commit it was folded into"
echo "PASS: a state-file rewrite by the gate is folded into the same commit, not a follow-up one"

echo "ALL PASS"
