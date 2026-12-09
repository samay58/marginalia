#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
HOOK_PATH="${REPO_DIR}/hooks/post-write.sh"
CLI_PATH="${REPO_DIR}/scripts/marginalia"

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing dependency: $1" >&2
    exit 1
  fi
}

require_cmd python3

tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

fake_log="${tmp_dir}/fake-app.log"
fake_bin="${tmp_dir}/fake-marginalia"

cat >"${fake_bin}" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${MARGINALIA_FAKE_LOG:-}" ]]; then
  echo "MARGINALIA_FAKE_LOG is required for fake binary" >&2
  exit 1
fi

if [[ "${1:-}" != "open" ]]; then
  echo "Expected first arg to be 'open'" >&2
  exit 1
fi
shift

file_path="${1:-}"
if [[ -z "${file_path}" ]]; then
  echo "Missing file path" >&2
  exit 1
fi
shift

out_path=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --out)
      out_path="${2:-}"
      shift 2
      ;;
    *)
      shift
      ;;
  esac
done

if [[ -z "${out_path}" ]]; then
  echo "Missing --out path" >&2
  exit 1
fi

timestamp() {
  python3 - <<'PY'
import time
print(f"{time.time():.6f}")
PY
}

start_ts="$(timestamp)"
printf 'start|%s|%s\n' "${file_path}" "${start_ts}" >> "${MARGINALIA_FAKE_LOG}"

sleep 0.6

bundle_dir="${TMPDIR:-/tmp}/marginalia-fake-bundle-$$-${RANDOM}"
mkdir -p "${bundle_dir}"
printf '# fake summary\n' > "${bundle_dir}/summary_for_agent.md"

cat > "${out_path}" <<JSON
{
  "status": "reviewed",
  "changes_made": true,
  "bundle_path": "${bundle_dir}",
  "session_duration_seconds": 1
}
JSON

end_ts="$(timestamp)"
printf 'end|%s|%s\n' "${file_path}" "${end_ts}" >> "${MARGINALIA_FAKE_LOG}"
EOF

chmod +x "${fake_bin}"

draft_one="${tmp_dir}/alpha-draft.md"
draft_two="${tmp_dir}/beta-draft.md"
cat >"${draft_one}" <<'EOF'
<!-- REVIEW -->
# Alpha Draft
EOF
cat >"${draft_two}" <<'EOF'
<!-- REVIEW -->
# Beta Draft
EOF

payload_one="$(
  python3 - "${draft_one}" <<'PY'
import json, sys
from pathlib import Path
p = sys.argv[1]
print(json.dumps({"tool_input": {"file_path": p, "content": Path(p).read_text(encoding="utf-8")}}))
PY
)"
payload_two="$(
  python3 - "${draft_two}" <<'PY'
import json, sys
from pathlib import Path
p = sys.argv[1]
print(json.dumps({"tool_input": {"file_path": p, "content": Path(p).read_text(encoding="utf-8")}}))
PY
)"

queue_dir="${tmp_dir}/queue"
state_dir="${tmp_dir}/state"
out_one="${tmp_dir}/hook-output-1.json"
out_two="${tmp_dir}/hook-output-2.json"

(
  printf '%s' "${payload_one}" \
    | MARGINALIA_REVIEW_MODE=async \
      MARGINALIA_QUEUE_DIR="${queue_dir}" \
      MARGINALIA_STATE_DIR="${state_dir}" \
      MARGINALIA_BIN_OVERRIDE="${fake_bin}" \
      MARGINALIA_FAKE_LOG="${fake_log}" \
      bash "${HOOK_PATH}" > "${out_one}"
) &
pid_one=$!

sleep 0.1

(
  printf '%s' "${payload_two}" \
    | MARGINALIA_REVIEW_MODE=async \
      MARGINALIA_QUEUE_DIR="${queue_dir}" \
      MARGINALIA_STATE_DIR="${state_dir}" \
      MARGINALIA_BIN_OVERRIDE="${fake_bin}" \
      MARGINALIA_FAKE_LOG="${fake_log}" \
      bash "${HOOK_PATH}" > "${out_two}"
) &
pid_two=$!

wait "${pid_one}"
wait "${pid_two}"

python3 - "${out_one}" "${out_two}" <<'PY'
import json, sys
for path in sys.argv[1:]:
    data = json.load(open(path, encoding="utf-8"))
    out = data.get("hookSpecificOutput") or {}
    assert out.get("hookEventName") == "PostToolUse", f"bad event in {path}: {data}"
    assert len(out.get("additionalContext") or "") > 0, f"empty context in {path}"
PY

python3 - "${fake_log}" <<'PY'
import sys

log_path = sys.argv[1]
active = 0
events = []

with open(log_path, "r", encoding="utf-8") as handle:
    for raw in handle:
        kind, file_path, timestamp = raw.strip().split("|", 2)
        events.append((kind, file_path, float(timestamp)))
        if kind == "start":
            if active != 0:
                raise SystemExit("queue violation: overlapping fake app starts detected")
            active = 1
        elif kind == "end":
            if active != 1:
                raise SystemExit("queue violation: end event without active run")
            active = 0
        else:
            raise SystemExit(f"unexpected log event kind: {kind}")

if active != 0:
    raise SystemExit("queue violation: run lock not released by end of log")

if len([event for event in events if event[0] == "start"]) != 2:
    raise SystemExit("expected two start events in fake app log")
if len([event for event in events if event[0] == "end"]) != 2:
    raise SystemExit("expected two end events in fake app log")
PY

# Validate non-frivolous gating: word floor, NO-REVIEW, routine Edit, cooldown, and Edit opt-in.
gate_log="${tmp_dir}/gate-app.log"
gate_state="${tmp_dir}/gate-state"
prose_dir="${REPO_DIR}/.tmp-hook-test-$$"
mkdir -p "${prose_dir}"
trap 'rm -rf "${tmp_dir}" "${prose_dir}"' EXIT

short_draft="${prose_dir}/short-draft.md"
printf '# Short note\n\nOnly ten words here.\n' > "${short_draft}"

long_draft="${prose_dir}/long-draft.md"
python3 - "${long_draft}" <<'PY'
import sys
words = " ".join(["signal"] * 420)
open(sys.argv[1], "w", encoding="utf-8").write(f"# Memo\n\n{words}\n")
PY

no_review_draft="${prose_dir}/suppressed-draft.md"
python3 - "${no_review_draft}" <<'PY'
import sys
words = " ".join(["signal"] * 420)
open(sys.argv[1], "w", encoding="utf-8").write(f"<!-- NO-REVIEW -->\n<!-- REVIEW -->\n# Memo\n\n{words}\n")
PY

run_gate_payload() {
  local payload="$1"
  printf '%s' "${payload}" \
    | MARGINALIA_QUEUE_DIR="${tmp_dir}/gate-queue" \
      MARGINALIA_STATE_DIR="${gate_state}" \
      MARGINALIA_BIN_OVERRIDE="${fake_bin}" \
      MARGINALIA_FAKE_LOG="${gate_log}" \
      bash "${HOOK_PATH}"
}

make_payload() {
  python3 - "$1" "$2" "${3:-}" "${4:-}" <<'PY'
import json, sys
from pathlib import Path
tool_name, file_path, old_str, new_str = sys.argv[1:5]
ti = {"file_path": file_path}
if tool_name == "Edit":
    ti["old_string"] = old_str
    ti["new_string"] = new_str
else:
    ti["content"] = Path(file_path).read_text(encoding="utf-8")
print(json.dumps({"tool_name": tool_name, "tool_input": ti}))
PY
}

# 1. Short draft (<400 words) must NOT trigger.
out="$(run_gate_payload "$(make_payload Write "${short_draft}")")"
[[ -z "${out}" ]] || { echo "short draft should not trigger"; exit 1; }

# 2. NO-REVIEW must suppress even long drafts with REVIEW marker.
out="$(run_gate_payload "$(make_payload Write "${no_review_draft}")")"
[[ -z "${out}" ]] || { echo "NO-REVIEW draft should not trigger"; exit 1; }

# 3. Routine Edit on a long draft must NOT trigger.
out="$(run_gate_payload "$(make_payload Edit "${long_draft}" "signal" "clarity")")"
[[ -z "${out}" ]] || { echo "routine Edit should not trigger"; exit 1; }

# 4. Write to long draft (>=400 words) MUST trigger once.
out="$(run_gate_payload "$(make_payload Write "${long_draft}")")"
[[ -n "${out}" ]] || { echo "long draft Write should trigger"; exit 1; }

# 5. Immediate repeat Write to same file within cooldown must NOT trigger.
out="$(run_gate_payload "$(make_payload Write "${long_draft}")")"
[[ -z "${out}" ]] || { echo "repeat Write during cooldown should not trigger"; exit 1; }

# 6. Edit that newly adds <!-- REVIEW --> MUST trigger even within cooldown.
out="$(run_gate_payload "$(make_payload Edit "${long_draft}" "# Memo" "<!-- REVIEW -->\n# Memo")")"
[[ -n "${out}" ]] || { echo "Edit adding <!-- REVIEW --> should trigger"; exit 1; }

# 7. Exact basename `draft.md` (>=400 words) MUST trigger once.
plain_draft="${prose_dir}/draft.md"
python3 - "${plain_draft}" <<'PY'
import sys
words = " ".join(["clarity"] * 420)
open(sys.argv[1], "w", encoding="utf-8").write(f"# Untitled Draft\n\n{words}\n")
PY
out="$(run_gate_payload "$(make_payload Write "${plain_draft}")")"
[[ -n "${out}" ]] || { echo "draft.md (>=400 words) should trigger"; exit 1; }

# 8. Quick-dismiss auto-snooze: closing an auto review in <=8s with changes_made=false snoozes subsequent auto drafts.
quick_dismiss_bin="${tmp_dir}/fake-quick-dismiss"
cat >"${quick_dismiss_bin}" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
out_path=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) out_path="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done
cat > "${out_path}" <<JSON
{
  "status": "reviewed",
  "changes_made": false,
  "bundle_path": null,
  "session_duration_seconds": 2
}
JSON
EOF
chmod +x "${quick_dismiss_bin}"

dismiss_draft_a="${prose_dir}/dismiss-a-draft.md"
dismiss_draft_b="${prose_dir}/dismiss-b-draft.md"
python3 - "${dismiss_draft_a}" "${dismiss_draft_b}" <<'PY'
import sys
words = " ".join(["editor"] * 420)
for p in sys.argv[1:]:
    open(p, "w", encoding="utf-8").write(f"# Memo\n\n{words}\n")
PY

out="$(
  printf '%s' "$(make_payload Write "${dismiss_draft_a}")" \
    | MARGINALIA_QUEUE_DIR="${tmp_dir}/gate-queue" \
      MARGINALIA_STATE_DIR="${gate_state}" \
      MARGINALIA_BIN_OVERRIDE="${quick_dismiss_bin}" \
      bash "${HOOK_PATH}"
)"
[[ "${out}" == *"auto-snoozed"* ]] || { echo "expected quick-dismiss auto-snooze notice, got: ${out}"; exit 1; }
[[ -f "${gate_state}/snooze-until" ]] || { echo "expected snooze-until file to be written"; exit 1; }

# Subsequent automatic draft during snooze must NOT trigger.
out="$(run_gate_payload "$(make_payload Write "${dismiss_draft_b}")")"
[[ -z "${out}" ]] || { echo "automatic draft should stay silent while snoozed"; exit 1; }

# 9. Explicit <!-- REVIEW --> bypasses AND clears snooze.
explicit_draft="${prose_dir}/explicit-bypass.md"
printf '<!-- REVIEW -->\n# Explicit Check\n' > "${explicit_draft}"
out="$(run_gate_payload "$(make_payload Write "${explicit_draft}")")"
[[ -n "${out}" ]] || { echo "explicit <!-- REVIEW --> should bypass snooze"; exit 1; }
[[ ! -f "${gate_state}/snooze-until" ]] || { echo "explicit <!-- REVIEW --> should clear snooze-until"; exit 1; }

# 10. Headless / disable guards suppress launches.
out="$(
  printf '%s' "$(make_payload Write "${dismiss_draft_b}")" \
    | MARGINALIA_DISABLE=1 \
      MARGINALIA_QUEUE_DIR="${tmp_dir}/gate-queue" \
      MARGINALIA_STATE_DIR="${gate_state}" \
      MARGINALIA_BIN_OVERRIDE="${fake_bin}" \
      MARGINALIA_FAKE_LOG="${gate_log}" \
      bash "${HOOK_PATH}"
)"
[[ -z "${out}" ]] || { echo "MARGINALIA_DISABLE=1 should suppress trigger"; exit 1; }

out="$(
  printf '%s' "$(make_payload Write "${dismiss_draft_b}")" \
    | SSH_CONNECTION="1.2.3.4 1234 5.6.7.8 22" \
      MARGINALIA_ENFORCE_HEADLESS_GUARD=1 \
      MARGINALIA_QUEUE_DIR="${tmp_dir}/gate-queue" \
      MARGINALIA_STATE_DIR="${gate_state}" \
      MARGINALIA_BIN_OVERRIDE="${fake_bin}" \
      MARGINALIA_FAKE_LOG="${gate_log}" \
      bash "${HOOK_PATH}"
)"
[[ -z "${out}" ]] || { echo "SSH headless guard should suppress trigger"; exit 1; }

out="$(
  printf '%s' "$(make_payload Write "${dismiss_draft_b}")" \
    | CLAUDE_SUBAGENT=1 \
      MARGINALIA_ENFORCE_HEADLESS_GUARD=1 \
      MARGINALIA_QUEUE_DIR="${tmp_dir}/gate-queue" \
      MARGINALIA_STATE_DIR="${gate_state}" \
      MARGINALIA_BIN_OVERRIDE="${fake_bin}" \
      MARGINALIA_FAKE_LOG="${gate_log}" \
      bash "${HOOK_PATH}"
)"
[[ -z "${out}" ]] || { echo "CLAUDE_SUBAGENT guard should suppress trigger"; exit 1; }

# 11. CLI snooze/wake commands write and remove the same snooze-until file.
MARGINALIA_STATE_DIR="${gate_state}" bash "${CLI_PATH}" snooze 15 >/dev/null
[[ -f "${gate_state}/snooze-until" ]] || { echo "marginalia snooze should create snooze-until"; exit 1; }
MARGINALIA_STATE_DIR="${gate_state}" bash "${CLI_PATH}" wake >/dev/null
[[ ! -f "${gate_state}/snooze-until" ]] || { echo "marginalia wake should remove snooze-until"; exit 1; }

# Validate CLI init async/sync config writes expected hook shape without duplicates.
hook_dir="${tmp_dir}/hooks"
mkdir -p "${hook_dir}"
cp "${HOOK_PATH}" "${hook_dir}/post-write.sh"
chmod +x "${hook_dir}/post-write.sh"
settings_path="${tmp_dir}/settings.json"

MARGINALIA_HOOK_DIR="${hook_dir}" bash "${CLI_PATH}" init --settings "${settings_path}" --async >/dev/null
python3 - "${settings_path}" "${hook_dir}/post-write.sh" <<'PY'
import json, sys
settings, hook = json.load(open(sys.argv[1])), sys.argv[2]
matches = [h for e in settings["hooks"]["PostToolUse"] for h in e["hooks"] if hook in h.get("command", "")]
assert len(matches) == 1, f"expected 1 async hook, got {matches}"
assert matches[0].get("async") is True
assert "MARGINALIA_REVIEW_MODE=async" in matches[0]["command"]
PY

MARGINALIA_HOOK_DIR="${hook_dir}" bash "${CLI_PATH}" init --settings "${settings_path}" --sync >/dev/null
python3 - "${settings_path}" "${hook_dir}/post-write.sh" <<'PY'
import json, sys
settings, hook = json.load(open(sys.argv[1])), sys.argv[2]
matches = [h for e in settings["hooks"]["PostToolUse"] for h in e["hooks"] if hook in h.get("command", "")]
assert len(matches) == 1, f"expected 1 sync hook, got {matches}"
assert not matches[0].get("async")
assert "MARGINALIA_REVIEW_MODE=async" not in matches[0]["command"]
PY

# Regression guard: shell syntax + no piped stdin into python3 heredoc in scripts/hooks.
bash -n "${HOOK_PATH}"
bash -n "${CLI_PATH}"
bash -n "${REPO_DIR}/scripts/install.sh"
if grep -En '\|\s*python3\b.*<<' "${HOOK_PATH}" "${CLI_PATH}" "${REPO_DIR}/scripts/install.sh"; then
  echo "Found piped stdin into python3 heredoc (heredoc overrides stdin)" >&2
  exit 1
fi

echo "hook-async-queue: all checks passed"
