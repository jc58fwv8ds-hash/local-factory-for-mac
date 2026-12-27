#!/bin/bash
# Strips CLAUDE*/AI_AGENT*/CODEX*/GEMINI_CLI*/CURSOR_* from the environment before running
# HarnessKernelPilot, matching eval/b5-runner/run_suite.py's _measurement_environment()
# exactly (same prefix list), then sets DEVELOPER_DIR the same way run_suite.py does.
#
# Generic version for this batch (realistic19): unlike realistic17/18's suite-task-only
# wrapper, this one just execs whatever HarnessKernelPilot invocation (--practical-new-app
# or --practical-repo-task, with all its own arguments) is passed in after <repo-root>.
#
# Usage: run_task_clean_env.sh <repo-root> -- <HarnessKernelPilot args...>
set -euo pipefail

REPO_ROOT="$1"; shift
if [ "${1:-}" = "--" ]; then shift; fi

UNSET_ARGS=()
while IFS='=' read -r k _; do
  case "$k" in
    CLAUDE*|AI_AGENT*|CODEX*|GEMINI_CLI*|CURSOR_*) UNSET_ARGS+=("-u" "$k") ;;
  esac
done < <(printenv)

echo "stripped $(( ${#UNSET_ARGS[@]} / 2 )) vars: $(for ((i=1;i<${#UNSET_ARGS[@]};i+=2)); do printf '%s ' "${UNSET_ARGS[i]}"; done)"

cd "$REPO_ROOT"
exec env "${UNSET_ARGS[@]}" DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  .build/debug/HarnessKernelPilot "$@"
