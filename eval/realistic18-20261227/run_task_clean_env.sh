#!/bin/bash
# Strips CLAUDE*/AI_AGENT*/CODEX*/GEMINI_CLI*/CURSOR_* from the environment before running
# HarnessKernelPilot --suite-task, matching eval/b5-runner/run_suite.py's _measurement_environment()
# exactly (same prefix list), then sets DEVELOPER_DIR the same way run_suite.py does.
#
# Usage: run_task_clean_env.sh <repo-root> <task.json> <model> <output-root> [extra kv args...]
set -euo pipefail

REPO_ROOT="$1"; TASK_JSON="$2"; MODEL="$3"; OUT_ROOT="$4"
shift 4 || true

UNSET_ARGS=()
while IFS='=' read -r k _; do
  case "$k" in
    CLAUDE*|AI_AGENT*|CODEX*|GEMINI_CLI*|CURSOR_*) UNSET_ARGS+=("-u" "$k") ;;
  esac
done < <(printenv)

echo "stripped $(( ${#UNSET_ARGS[@]} / 2 )) vars: $(for ((i=1;i<${#UNSET_ARGS[@]};i+=2)); do printf '%s ' "${UNSET_ARGS[i]}"; done)"

cd "$REPO_ROOT"
exec env "${UNSET_ARGS[@]}" DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  .build/debug/HarnessKernelPilot --suite-task "$REPO_ROOT" "$TASK_JSON" "$MODEL" "$OUT_ROOT" "$@"
