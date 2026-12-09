#!/bin/bash
# Marginalia Claude Code Hook
# Supports sync and async review modes with single-instance queueing and
# non-frivolous gating so Marginalia only opens for real drafts.
#
# Trigger rules (default):
# - Explicit opt-in: file contains `<!-- REVIEW -->` (on Write, or newly added on Edit)
# - Long-form drafts: Write to `*-draft.md` with >= MARGINALIA_MIN_WORDS prose words (default 400)
#   excluding frontmatter, code blocks, and HTML comments
# - Never triggers when file contains `<!-- NO-REVIEW -->`
# - Never triggers on routine Edit calls (e.g. applying feedback) unless `<!-- REVIEW -->` was just added
# - Skips /tmp, /scratchpad, /.claude, /.git, /node_modules, /_archive for automatic `*-draft.md` matches
# - Per-file cooldown of MARGINALIA_COOLDOWN_MINUTES (default 30) so revisions do not respawn the app
#
# Optional env vars:
# - MARGINALIA_REVIEW_MODE=sync|async
# - MARGINALIA_REVIEW_REGEX='/(docs|drafts)/.*\.md$'  (overrides default word/path/cooldown gates)
# - MARGINALIA_MIN_WORDS=400
# - MARGINALIA_COOLDOWN_MINUTES=30
# - MARGINALIA_STATE_DIR=~/.local/state/marginalia
# - MARGINALIA_QUEUE_DIR=/tmp/marginalia-review-queue
# - MARGINALIA_QUEUE_POLL_SECONDS=0.25
# - MARGINALIA_QUEUE_MAX_WAIT_SECONDS=7200
# - MARGINALIA_BIN_OVERRIDE=/path/to/test/binary

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

REVIEW_MODE="${MARGINALIA_REVIEW_MODE:-sync}"
QUEUE_DIR="${MARGINALIA_QUEUE_DIR:-/tmp/marginalia-review-queue}"
STATE_DIR="${MARGINALIA_STATE_DIR:-${XDG_STATE_HOME:-${HOME}/.local/state}/marginalia}"
REQUESTS_DIR="${QUEUE_DIR}/requests"
RUN_LOCK_DIR="${QUEUE_DIR}/run.lock"
COUNTER_LOCK_DIR="${QUEUE_DIR}/counter.lock"
COUNTER_FILE="${QUEUE_DIR}/counter.txt"
QUEUE_POLL_SECONDS="${MARGINALIA_QUEUE_POLL_SECONDS:-0.25}"
QUEUE_MAX_WAIT_SECONDS="${MARGINALIA_QUEUE_MAX_WAIT_SECONDS:-7200}"

REQUEST_FILE=""
LOCK_ACQUIRED=false
QUEUE_WAIT_SECONDS=0
status_file=""

case "${REVIEW_MODE}" in
  sync|async) ;;
  *)
    REVIEW_MODE="sync"
    ;;
esac

output_hook_response() {
  local message="$1"
  python3 - "${message}" <<'PY'
import json
import sys

print(json.dumps({
    "hookSpecificOutput": {
        "hookEventName": "PostToolUse",
        "additionalContext": sys.argv[1],
    }
}))
PY
}

read_json_field() {
  local file="$1"
  local key="$2"
  local default_val="${3:-}"
  python3 - "${file}" "${key}" "${default_val}" <<'PY'
import json
import sys

path, key, default_val = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    with open(path, "r", encoding="utf-8") as handle:
        data = json.load(handle)
    val = data.get(key)
    print(default_val if val is None or val == "" else val)
except Exception:
    print(default_val)
PY
}

read_lock_owner_pid() {
  if [[ -f "${RUN_LOCK_DIR}/pid" ]]; then
    cat "${RUN_LOCK_DIR}/pid" 2>/dev/null || true
  fi
}

clear_stale_run_lock() {
  if [[ ! -d "${RUN_LOCK_DIR}" ]]; then
    return
  fi
  local owner_pid
  owner_pid="$(read_lock_owner_pid)"
  if [[ -z "${owner_pid}" ]]; then
    rm -rf "${RUN_LOCK_DIR}" 2>/dev/null || true
    return
  fi
  if ! kill -0 "${owner_pid}" 2>/dev/null; then
    rm -rf "${RUN_LOCK_DIR}" 2>/dev/null || true
  fi
}

release_run_lock() {
  if [[ "${LOCK_ACQUIRED}" != "true" ]]; then
    return
  fi
  if [[ -d "${RUN_LOCK_DIR}" ]]; then
    local owner_pid
    owner_pid="$(read_lock_owner_pid)"
    if [[ -z "${owner_pid}" || "${owner_pid}" == "$$" ]]; then
      rm -rf "${RUN_LOCK_DIR}" 2>/dev/null || true
    fi
  fi
  LOCK_ACQUIRED=false
}

cleanup() {
  if [[ -n "${status_file}" ]]; then
    rm -f "${status_file}"
  fi
  if [[ -n "${REQUEST_FILE}" ]]; then
    rm -f "${REQUEST_FILE}" 2>/dev/null || true
  fi
  release_run_lock
}
trap cleanup EXIT

queue_token() {
  local sequence
  sequence="$(next_queue_sequence)"
  printf '%s-%s' "${sequence}" "$$"
}

read_counter_lock_owner_pid() {
  if [[ -f "${COUNTER_LOCK_DIR}/pid" ]]; then
    cat "${COUNTER_LOCK_DIR}/pid" 2>/dev/null || true
  fi
}

acquire_counter_lock() {
  while true; do
    if mkdir "${COUNTER_LOCK_DIR}" 2>/dev/null; then
      printf '%s\n' "$$" > "${COUNTER_LOCK_DIR}/pid"
      return 0
    fi

    local owner_pid
    owner_pid="$(read_counter_lock_owner_pid)"
    if [[ -z "${owner_pid}" ]] || ! kill -0 "${owner_pid}" 2>/dev/null; then
      rm -rf "${COUNTER_LOCK_DIR}" 2>/dev/null || true
      continue
    fi
    sleep "${QUEUE_POLL_SECONDS}"
  done
}

release_counter_lock() {
  if [[ ! -d "${COUNTER_LOCK_DIR}" ]]; then
    return
  fi
  local owner_pid
  owner_pid="$(read_counter_lock_owner_pid)"
  if [[ -z "${owner_pid}" || "${owner_pid}" == "$$" ]]; then
    rm -rf "${COUNTER_LOCK_DIR}" 2>/dev/null || true
  fi
}

next_queue_sequence() {
  mkdir -p "${QUEUE_DIR}"
  acquire_counter_lock

  local current=0
  if [[ -f "${COUNTER_FILE}" ]]; then
    current="$(cat "${COUNTER_FILE}" 2>/dev/null || echo 0)"
  fi
  if ! [[ "${current}" =~ ^[0-9]+$ ]]; then
    current=0
  fi

  local next=$((current + 1))
  printf '%s\n' "${next}" > "${COUNTER_FILE}"
  release_counter_lock

  printf '%012d' "${next}"
}

enqueue_request() {
  mkdir -p "${REQUESTS_DIR}"
  REQUEST_FILE="${REQUESTS_DIR}/$(queue_token).req"
  printf '%s\n' "${file_path}" > "${REQUEST_FILE}"
}

is_request_head() {
  local head=""
  head="$(
    find "${REQUESTS_DIR}" -maxdepth 1 -type f -name '*.req' -print 2>/dev/null \
      | LC_ALL=C sort \
      | head -n 1
  )"
  [[ -n "${head}" && "${head}" == "${REQUEST_FILE}" ]]
}

acquire_queue_slot() {
  local start_ts now_ts
  start_ts="$(date +%s)"

  while true; do
    clear_stale_run_lock
    if is_request_head; then
      if mkdir "${RUN_LOCK_DIR}" 2>/dev/null; then
        printf '%s\n' "$$" > "${RUN_LOCK_DIR}/pid"
        LOCK_ACQUIRED=true

        # Ensure queue head didn't change between checks.
        if ! is_request_head; then
          release_run_lock
        else
          rm -f "${REQUEST_FILE}"
          REQUEST_FILE=""
          now_ts="$(date +%s)"
          QUEUE_WAIT_SECONDS=$((now_ts - start_ts))
          return 0
        fi
      fi
    fi

    now_ts="$(date +%s)"
    if (( now_ts - start_ts > QUEUE_MAX_WAIT_SECONDS )); then
      return 1
    fi
    sleep "${QUEUE_POLL_SECONDS}"
  done
}

launch_and_wait() {
  local local_release="${REPO_DIR}/src-tauri/target/release/marginalia"
  local local_debug="${REPO_DIR}/src-tauri/target/debug/marginalia"
  local local_app="${REPO_DIR}/src-tauri/target/release/bundle/macos/Marginalia.app"
  local user_app="${HOME}/Applications/Marginalia.app"
  local configured_app="${MARGINALIA_APP_PATH:-/Applications/Marginalia.app}"

  if [[ -n "${MARGINALIA_BIN_OVERRIDE:-}" ]]; then
    if [[ ! -x "${MARGINALIA_BIN_OVERRIDE}" ]]; then
      output_hook_response "Marginalia hook matched, but MARGINALIA_BIN_OVERRIDE is not executable: ${MARGINALIA_BIN_OVERRIDE}."
      exit 0
    fi
    "${MARGINALIA_BIN_OVERRIDE}" open "${file_path}" --out "${status_file}"
    return
  fi

  if [[ -d "${configured_app}" ]]; then
    open -W "${configured_app}" --args open "${file_path}" --out "${status_file}"
    return
  fi

  if [[ -d "${user_app}" ]]; then
    open -W "${user_app}" --args open "${file_path}" --out "${status_file}"
    return
  fi

  if [[ -d "${local_app}" ]]; then
    open -W "${local_app}" --args open "${file_path}" --out "${status_file}"
    return
  fi

  if [[ -d /Applications/Marginalia.app ]]; then
    open -W -a Marginalia --args open "${file_path}" --out "${status_file}"
    return
  fi

  if [[ -x "${local_release}" ]]; then
    "${local_release}" open "${file_path}" --out "${status_file}"
    return
  fi

  if command -v marginalia >/dev/null 2>&1; then
    marginalia open "${file_path}" --out "${status_file}"
    return
  fi

  if [[ -x "${local_debug}" ]] && curl -fsS "http://localhost:1420" >/dev/null 2>&1; then
    "${local_debug}" open "${file_path}" --out "${status_file}"
    return
  fi

  output_hook_response "Marginalia hook matched, but no runnable app was found. Install/build Marginalia, then retry (from source: pnpm tauri:build:app)."
  exit 0
}

# Evaluate trigger rules, anti-frivolous gates, and cooldown in one pass.
# Prints the resolved file_path on stdout when a review should launch, or nothing to skip.
file_path="$(
  MARGINALIA_STATE_DIR="${STATE_DIR}" python3 -c '
import hashlib
import json
import os
import re
import sys
import time
from pathlib import Path

REVIEW_MARKER = "<!-- REVIEW -->"
NO_REVIEW_MARKER = "<!-- NO-REVIEW -->"
SKIP_PARTS = ("/_archive/", "/.claude/", "/.git/", "/node_modules/", "/scratchpad/", "/tmp/", "/private/tmp/")

raw = sys.stdin.read()
if not raw.strip():
    raise SystemExit(0)

try:
    event = json.loads(raw)
except json.JSONDecodeError:
    raise SystemExit(0)

tool_name = str(event.get("tool_name") or "")
tool_input = event.get("tool_input") or {}
file_path = str(tool_input.get("file_path") or "")
if not file_path:
    raise SystemExit(0)

content = tool_input.get("content")
if content is None:
    try:
        content = Path(file_path).read_text(encoding="utf-8")
    except OSError:
        content = ""
content = str(content)

if NO_REVIEW_MARKER in content:
    raise SystemExit(0)

regex_override = os.environ.get("MARGINALIA_REVIEW_REGEX", "")
if regex_override:
    if re.search(regex_override, file_path):
        print(file_path)
    raise SystemExit(0)

if not (file_path.endswith(".md") or file_path.endswith(".markdown")):
    raise SystemExit(0)

def prose_word_count(text: str) -> int:
    text = re.sub(r"\A---\r?\n.*?\r?\n---\r?\n", "", text, flags=re.DOTALL)
    text = re.sub(r"```.*?```", "", text, flags=re.DOTALL)
    text = re.sub(r"<!--.*?-->", "", text, flags=re.DOTALL)
    return len(re.findall(r"[A-Za-z0-9][\w'\''’-]*", text))

explicit_opt_in = False
if tool_name == "Edit":
    new_str = str(tool_input.get("new_string") or "")
    old_str = str(tool_input.get("old_string") or "")
    if REVIEW_MARKER in new_str and REVIEW_MARKER not in old_str:
        explicit_opt_in = True
    else:
        raise SystemExit(0)
elif REVIEW_MARKER in content:
    explicit_opt_in = True

should_review = False
if explicit_opt_in:
    should_review = True
elif file_path.endswith("-draft.md"):
    if not any(part in file_path for part in SKIP_PARTS):
        try:
            min_words = int(os.environ.get("MARGINALIA_MIN_WORDS", "400"))
        except ValueError:
            min_words = 400
        if prose_word_count(content) >= min_words:
            should_review = True

if not should_review:
    raise SystemExit(0)

# Enforce per-file cooldown unless disabled or explicitly opted in via Edit.
try:
    cooldown_min = float(os.environ.get("MARGINALIA_COOLDOWN_MINUTES", "30"))
except ValueError:
    cooldown_min = 30.0

bypass_cooldown = (tool_name == "Edit" and explicit_opt_in) or cooldown_min <= 0
if not bypass_cooldown:
    state_root = Path(os.environ.get("MARGINALIA_STATE_DIR") or (Path.home() / ".local/state/marginalia")) / "cooldown"
    stamp = state_root / hashlib.sha1(os.path.abspath(file_path).encode("utf-8")).hexdigest()
    if stamp.exists() and (time.time() - stamp.stat().st_mtime) < cooldown_min * 60:
        raise SystemExit(0)
    try:
        state_root.mkdir(parents=True, exist_ok=True)
        stamp.write_text(file_path, encoding="utf-8")
    except OSError:
        pass

print(file_path)
'
)"

if [[ -z "${file_path}" ]]; then
  exit 0
fi

status_file="/tmp/marginalia-$$-${RANDOM}.json"

enqueue_request
if ! acquire_queue_slot; then
  output_hook_response "Marginalia review queue timed out after ${QUEUE_MAX_WAIT_SECONDS}s. Ask the user whether to retry review."
  exit 0
fi

launch_and_wait

if [[ ! -f "${status_file}" ]]; then
  output_hook_response "User review was interrupted (app terminated unexpectedly). Ask the user how they would like to proceed."
  exit 0
fi

status="$(read_json_field "${status_file}" "status" "unknown")"
bundle_path="$(read_json_field "${status_file}" "bundle_path" "")"

mode_prefix=""
if [[ "${REVIEW_MODE}" == "async" ]]; then
  mode_prefix="Async review completed. "
fi
queue_note=""
if (( QUEUE_WAIT_SECONDS > 0 )); then
  queue_note="(queued ${QUEUE_WAIT_SECONDS}s) "
fi

case "${status}" in
  reviewed)
    if [[ -n "${bundle_path}" ]]; then
      summary_path="${bundle_path}/summary_for_agent.md"
      output_hook_response "${mode_prefix}${queue_note}User reviewed and provided feedback. Read ${summary_path} for revision guidance, then revise the draft accordingly."
    else
      output_hook_response "${mode_prefix}${queue_note}User reviewed and approved the draft without changes. No revisions needed."
    fi
    ;;
  cancelled)
    output_hook_response "${mode_prefix}${queue_note}User cancelled the review. Ask if they want to continue with the draft as-is or make changes."
    ;;
  error)
    error_msg="$(read_json_field "${status_file}" "error" "unknown error")"
    output_hook_response "${mode_prefix}${queue_note}Review encountered an error: ${error_msg}. Ask the user how to proceed."
    ;;
  *)
    output_hook_response "${mode_prefix}${queue_note}Review completed with unexpected status. Ask the user for feedback."
    ;;
esac

exit 0
