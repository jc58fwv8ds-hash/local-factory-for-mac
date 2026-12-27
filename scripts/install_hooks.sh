#!/bin/bash
# Installs scripts/hooks/pre-commit into .git/hooks/pre-commit (not tracked by git itself,
# so this must be re-run after a fresh clone -- see
# eval/coverage-audit-20261227/SELF-AUDIT-REGRESSION-RECURRENCE-20261228.md for why this
# exists). Idempotent: safe to re-run.
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"

cp scripts/hooks/pre-commit .git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
echo "installed: .git/hooks/pre-commit -> scripts/regression_gate.sh on every commit"
