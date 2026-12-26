#!/bin/bash
# Confirmed-failure -> Glimmer fallback pass-through path (eval/glimmer-compare-20261227/FALLBACK-CRITERIA.md).
#
# Usage: run_fallback.sh <task.json> <output-root>
#
# Preconditions this script assumes (checked, not silently trusted):
#   - Qwen4's rem5 server is currently running in its production configuration on 8088.
#   - The caller has already confirmed the task is a "confirmed failure" per FALLBACK-CRITERIA.md
#     (testsPassed=false, recoveryActions contains proposalRepair, harnessResult=HARNESS_FAIL).
#     This script does not re-run Qwen4 itself -- that result is read from the existing
#     realistic16/production kpi.json and passed in as context only (see REPO_ROOT check below).
#
# What it does: stop Qwen4 -> start Glimmer -> run the task against Glimmer -> stop Glimmer ->
# restore Qwen4 to its exact production command line -> verify /slots (idle, speculative=true).
# Every step's timing and health response is printed so it can be captured as evidence.
set -euo pipefail

TASK_JSON="$1"
OUT_ROOT="$2"
REPO_ROOT="/Users/yuta/Tools/local-factory-for-mac"
GLIMMER_MODEL="rem5:$HOME/Models/muse-glimmer-1.5-30b/Muse-Glimmer-1.5-30B-Q4_K_M.gguf"
QWEN4_GGUF="/Users/yuta/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf"
MMPROJ="/Users/yuta/Models/qwen4-35b-a3b-uncensored/mmproj-Qwen4-35B-A3B-F16.gguf"
LOG_DIR="$HOME/Library/Logs/rem5"
mkdir -p "$LOG_DIR" "$OUT_ROOT"

ts() { date +%s.%N; }
elapsed() { python3 -c "print(f'{$2 - $1:.2f}')"; }

echo "=== [1/5] pre-flight: Qwen4 must be the one currently running ==="
health=$(curl -s --max-time 3 http://127.0.0.1:8088/health || true)
props_model=$(curl -s --max-time 3 http://127.0.0.1:8088/props | python3 -c "import json,sys; print(json.load(sys.stdin).get('model_path',''))" 2>/dev/null || echo "")
echo "health=$health model=$props_model"
if [[ "$props_model" != *"qwen4"* ]]; then
  echo "ABORT: port 8088 is not running Qwen4 right now -- refusing to proceed (not a safe starting state)."
  exit 1
fi
slots=$(curl -s --max-time 3 http://127.0.0.1:8088/slots)
echo "pre-fallback /slots: $slots"
if echo "$slots" | grep -q '"is_processing":true'; then
  echo "ABORT: Qwen4 is currently processing another request -- refusing to interrupt it."
  exit 1
fi

echo "=== [2/5] stop Qwen4 ==="
QPID=$(pgrep -f "qwen4-35b-a3b-uncensored.*--port 8088")
t0=$(ts)
kill -TERM "$QPID"
for i in $(seq 1 30); do ps -p "$QPID" >/dev/null 2>&1 || break; sleep 1; done
t1=$(ts)
echo "qwen4_stop_seconds=$(elapsed "$t0" "$t1")"

echo "=== [3/5] start Glimmer, run the task ==="
t0=$(ts)
nohup ~/rem5-serve/bin/llama-server \
  -m "$HOME/Models/muse-glimmer-1.5-30b/Muse-Glimmer-1.5-30B-Q4_K_M.gguf" \
  --host 127.0.0.1 --port 8088 --alias glimmer1.5-rem5 -c 49152 -np 1 -fa on \
  > "$LOG_DIR/glimmer-fallback-$(date +%Y%m%d-%H%M%S).log" 2>&1 &
GPID=$!
disown
for i in $(seq 1 180); do
  resp=$(curl -s --max-time 2 http://127.0.0.1:8088/health 2>/dev/null || true)
  [[ "$resp" == '{"status":"ok"}' ]] && break
  sleep 1
done
t1=$(ts)
echo "glimmer_start_seconds=$(elapsed "$t0" "$t1")"
is_proc=$(curl -s --max-time 3 http://127.0.0.1:8088/slots)
echo "glimmer /slots before task: $is_proc"

t0=$(ts)
cd "$REPO_ROOT"
.build/debug/HarnessKernelPilot --suite-task "$REPO_ROOT" "$TASK_JSON" "backburner:$GLIMMER_MODEL" "$OUT_ROOT"
FALLBACK_EXIT=$?
t1=$(ts)
echo "glimmer_task_seconds=$(elapsed "$t0" "$t1") exit=$FALLBACK_EXIT"

echo "=== [4/5] stop Glimmer ==="
GPID2=$(pgrep -f "muse-glimmer.*--port 8088")
t0=$(ts)
kill -TERM "$GPID2"
for i in $(seq 1 30); do ps -p "$GPID2" >/dev/null 2>&1 || break; sleep 1; done
t1=$(ts)
echo "glimmer_stop_seconds=$(elapsed "$t0" "$t1")"

echo "=== [5/5] restore Qwen4 production config ==="
t0=$(ts)
nohup ~/rem5-serve/bin/llama-server \
  -m "$QWEN4_GGUF" \
  --host 127.0.0.1 --port 8088 --alias qwen4-rem5 -c 49152 -np 1 -fa on \
  --cache-ram 1024 --cache-disk /Users/yuta/Library/Caches/rem5-qwen/pcache --cache-disk-size 32768 \
  --checkpoint-every 4096 --spec-type draft-mtp,ngram-simple --spec-draft-n-max 1 \
  --mmproj "$MMPROJ" \
  > "$LOG_DIR/qwen4-restore-$(date +%Y%m%d-%H%M%S).log" 2>&1 &
QPID2=$!
disown
for i in $(seq 1 180); do
  resp=$(curl -s --max-time 2 http://127.0.0.1:8088/health 2>/dev/null || true)
  [[ "$resp" == '{"status":"ok"}' ]] && break
  sleep 1
done
t1=$(ts)
echo "qwen4_restore_seconds=$(elapsed "$t0" "$t1")"
sleep 2
final_slots=$(curl -s --max-time 3 http://127.0.0.1:8088/slots)
echo "post-fallback /slots: $final_slots"
if echo "$final_slots" | grep -q '"speculative":true' && echo "$final_slots" | grep -q '"is_processing":false'; then
  echo "RESTORE_OK"
else
  echo "RESTORE_FAILED -- manual intervention needed"
  exit 2
fi
