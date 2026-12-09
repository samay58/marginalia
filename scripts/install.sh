#!/usr/bin/env bash
set -euo pipefail

APP_NAME="Marginalia"
REPO="${MARGINALIA_REPO:-samay58/marginalia}"
REF="${MARGINALIA_REF:-}"
DMG_URL="${MARGINALIA_DMG_URL:-}"
APP_DIR="${MARGINALIA_APP_DIR:-}"
APP_DIR_EXPLICIT=false
if [[ -n "${APP_DIR}" ]]; then
  APP_DIR_EXPLICIT=true
fi
BIN_DIR="${MARGINALIA_BIN_DIR:-}"
HOOK_MATCHER="${MARGINALIA_HOOK_MATCHER:-Write|Edit}"
HOOK_MODE="${MARGINALIA_HOOK_MODE:-sync}"

WITH_CLAUDE=false
CLAUDE_SCOPE="project"

usage() {
  cat <<'EOF'
Marginalia installer (macOS)

Usage:
  ./scripts/install.sh [options]

Options:
  --with-claude          Write Claude Code hook config after install
  --global               Use ~/.claude/settings.json (default: per-project)
  --project              Use ./.claude/settings.json
  --async                Configure Claude hook in async mode (non-blocking)
  --sync                 Configure Claude hook in sync mode (blocking; default)
  --repo <owner/name>    GitHub repo (default: samay58/marginalia)
  --ref <tag>            Release tag or ref (default: latest release)
  --dmg-url <url>        Direct DMG download URL
  --app-dir <path>       Install directory for Marginalia.app
  --bin-dir <path>       Install directory for marginalia CLI
  -h, --help             Show help
EOF
}

log() {
  printf '%s\n' "$*" >&2
}

die() {
  log "$*"
  exit 1
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    die "Missing dependency: $1"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --with-claude)
      WITH_CLAUDE=true
      shift
      ;;
    --global)
      CLAUDE_SCOPE="global"
      shift
      ;;
    --project)
      CLAUDE_SCOPE="project"
      shift
      ;;
    --async)
      HOOK_MODE="async"
      shift
      ;;
    --sync)
      HOOK_MODE="sync"
      shift
      ;;
    --repo)
      REPO="${2:-}"
      shift 2
      ;;
    --ref)
      REF="${2:-}"
      shift 2
      ;;
    --dmg-url)
      DMG_URL="${2:-}"
      shift 2
      ;;
    --app-dir)
      APP_DIR="${2:-}"
      APP_DIR_EXPLICIT=true
      shift 2
      ;;
    --bin-dir)
      BIN_DIR="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "Unknown option: $1"
      ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  die "This installer currently supports macOS only."
fi

require_cmd curl
require_cmd hdiutil
require_cmd python3

tmp_dir="$(mktemp -d)"
mount_dir=""

cleanup() {
  if [[ -n "${mount_dir}" && -d "${mount_dir}" ]]; then
    hdiutil detach "${mount_dir}" -quiet || true
  fi
  if [[ -d "${tmp_dir}" ]]; then
    rm -rf "${tmp_dir}"
  fi
}
trap cleanup EXIT

fetch_release_json() {
  local out_path="$1"
  local api_url="https://api.github.com/repos/${REPO}/releases/latest"
  if [[ -n "${REF}" ]]; then
    api_url="https://api.github.com/repos/${REPO}/releases/tags/${REF}"
  fi
  curl -fsSL "${api_url}" -o "${out_path}"
}

release_json_path="${tmp_dir}/release.json"
if [[ -z "${DMG_URL}" || -z "${REF}" ]]; then
  fetch_release_json "${release_json_path}"
fi

if [[ -z "${REF}" ]]; then
  REF="$(
    python3 - "${release_json_path}" <<'PY'
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as handle:
    data = json.load(handle)
print(data.get("tag_name", ""))
PY
  )"
fi

if [[ -z "${DMG_URL}" ]]; then
  HOST_ARCH="$(uname -m)"
  DMG_URL="$(
    python3 - "${release_json_path}" "${HOST_ARCH}" <<'PY' || true
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as handle:
    data = json.load(handle)
arch = sys.argv[2].lower()
dmgs = [
    (asset.get("name", ""), asset.get("browser_download_url", ""))
    for asset in data.get("assets", [])
    if asset.get("name", "").lower().endswith(".dmg") and asset.get("browser_download_url")
]
if not dmgs:
    raise SystemExit(1)

preferred = ("aarch64", "arm64") if arch in ("arm64", "aarch64") else ("x64", "x86_64", "amd64")
for token in (*preferred, "universal"):
    for name, url in dmgs:
        if token in name.lower():
            print(url)
            raise SystemExit(0)

print(dmgs[0][1])
PY
  )"
fi

if [[ -z "${REF}" ]]; then
  die "Could not determine release tag. Set MARGINALIA_REF."
fi

if [[ -z "${DMG_URL}" ]]; then
  die "Could not find a DMG asset. Set MARGINALIA_DMG_URL."
fi

dmg_path="${tmp_dir}/${APP_NAME}.dmg"
log "Downloading DMG..."
curl -fsSL "${DMG_URL}" -o "${dmg_path}"

mount_dir="${tmp_dir}/mount"
mkdir -p "${mount_dir}"
hdiutil attach "${dmg_path}" -nobrowse -quiet -mountpoint "${mount_dir}"

app_source="$(find "${mount_dir}" -maxdepth 1 -name "*.app" -type d -print -quit)"
if [[ -z "${app_source}" ]]; then
  die "No .app found inside the DMG."
fi

install_app() {
  local source_app="$1"
  if [[ -z "${APP_DIR}" ]]; then
    if [[ -w "/Applications" ]]; then
      APP_DIR="/Applications"
    elif [[ -t 0 ]] && sudo -n true 2>/dev/null; then
      APP_DIR="/Applications"
    else
      APP_DIR="${HOME}/Applications"
    fi
  fi

  local target_app="${APP_DIR}/$(basename "${source_app}")"
  local target_parent
  target_parent="$(dirname "${target_app}")"

  if [[ ! -d "${target_parent}" ]]; then
    if [[ -w "$(dirname "${target_parent}")" ]]; then
      mkdir -p "${target_parent}"
    else
      sudo mkdir -p "${target_parent}"
    fi
  fi

  local backup=""
  if [[ -d "${target_app}" ]]; then
    backup="${target_app}.bak.$(date +%Y%m%d%H%M%S)"
    log "Existing app found, staging rollback copy at ${backup}"
    if [[ -w "${target_parent}" ]]; then
      mv "${target_app}" "${backup}"
    else
      sudo mv "${target_app}" "${backup}"
    fi
  fi

  log "Installing ${APP_NAME}.app to ${APP_DIR}"
  if [[ -w "${target_parent}" ]]; then
    if ditto "${source_app}" "${target_app}"; then
      xattr -dr com.apple.quarantine "${target_app}" 2>/dev/null || true
      if [[ -n "${backup}" && -d "${backup}" ]]; then
        rm -rf "${backup}"
      fi
    else
      if [[ -n "${backup}" && -d "${backup}" ]]; then
        mv "${backup}" "${target_app}" || true
      fi
      die "Failed to copy ${APP_NAME}.app to ${target_app}"
    fi
  else
    if sudo ditto "${source_app}" "${target_app}"; then
      sudo xattr -dr com.apple.quarantine "${target_app}" 2>/dev/null || true
      if [[ -n "${backup}" && -d "${backup}" ]]; then
        sudo rm -rf "${backup}"
      fi
    else
      if [[ -n "${backup}" && -d "${backup}" ]]; then
        sudo mv "${backup}" "${target_app}" || true
      fi
      die "Failed to copy ${APP_NAME}.app to ${target_app}"
    fi
  fi
}

install_cli() {
  local cli_url="https://raw.githubusercontent.com/${REPO}/${REF}/scripts/marginalia"
  local target_dir="${BIN_DIR}"
  if [[ -z "${target_dir}" ]]; then
    if [[ -d "/opt/homebrew/bin" && -w "/opt/homebrew/bin" && ":${PATH}:" == *":/opt/homebrew/bin:"* ]]; then
      target_dir="/opt/homebrew/bin"
    elif [[ -d "/usr/local/bin" && -w "/usr/local/bin" && ":${PATH}:" == *":/usr/local/bin:"* ]]; then
      target_dir="/usr/local/bin"
    else
      target_dir="${HOME}/.local/bin"
    fi
  fi

  if [[ ! -d "${target_dir}" ]]; then
    mkdir -p "${target_dir}" 2>/dev/null || sudo mkdir -p "${target_dir}"
  fi

  local target_cli="${target_dir}/marginalia"
  log "Installing CLI to ${target_cli}"
  if [[ -w "${target_dir}" ]]; then
    curl -fsSL "${cli_url}" -o "${target_cli}"
    chmod +x "${target_cli}"
  else
    local tmp_cli="${tmp_dir}/marginalia"
    curl -fsSL "${cli_url}" -o "${tmp_cli}"
    chmod +x "${tmp_cli}"
    sudo mv "${tmp_cli}" "${target_cli}"
  fi

  if [[ ":${PATH}:" != *":${target_dir}:"* ]]; then
    local rc_file="${HOME}/.zshrc"
    if [[ "${SHELL:-}" == *"/bash" ]]; then
      rc_file="${HOME}/.bash_profile"
    fi
    log "Add ${target_dir} to your PATH:"
    log "  echo 'export PATH=\"${target_dir}:\$PATH\"' >> ${rc_file} && source ${rc_file}"
  fi
}

install_hook() {
  local hook_dir="${HOME}/.marginalia/hooks"
  local hook_path="${hook_dir}/post-write.sh"
  local hook_url="https://raw.githubusercontent.com/${REPO}/${REF}/hooks/post-write.sh"

  mkdir -p "${hook_dir}"
  log "Installing hook to ${hook_path}"
  curl -fsSL "${hook_url}" -o "${hook_path}"
  chmod +x "${hook_path}"
}

configure_claude_settings() {
  local settings_path="$1"
  local hook_path="$2"
  local hook_mode="$3"

  python3 - "${settings_path}" "${hook_path}" "${HOOK_MATCHER}" "${hook_mode}" <<'PY'
import json
import os
import shlex
import sys

settings_path, hook_path, matcher, hook_mode = sys.argv[1:]
if hook_mode not in {"sync", "async"}:
    hook_mode = "sync"

data = {}
if os.path.exists(settings_path):
    with open(settings_path, "r") as handle:
        try:
            data = json.load(handle)
        except json.JSONDecodeError as exc:
            sys.stderr.write(f"Invalid JSON in {settings_path}: {exc}\n")
            sys.exit(1)

hooks = data.get("hooks") or {}
post_tool_use = hooks.get("PostToolUse") or []
if not isinstance(post_tool_use, list):
    post_tool_use = [post_tool_use]

quoted_hook = shlex.quote(hook_path)
if hook_mode == "async":
    command = f"MARGINALIA_REVIEW_MODE=async bash {quoted_hook}"
else:
    command = f"bash {quoted_hook}"

hook_entry = {
    "type": "command",
    "command": command,
    "timeout": 1800000,
}
if hook_mode == "async":
    hook_entry["async"] = True

entry = {
    "matcher": matcher,
    "hooks": [hook_entry],
}

def references_marginalia_hook(existing):
    if not isinstance(existing, dict):
        return False
    hooks_list = existing.get("hooks")
    if not isinstance(hooks_list, list):
        return False
    for hook in hooks_list:
        if not isinstance(hook, dict):
            continue
        if hook.get("type") != "command":
            continue
        command_text = hook.get("command", "")
        if hook_path in command_text or quoted_hook in command_text:
            return True
    return False

post_tool_use = [existing for existing in post_tool_use if not references_marginalia_hook(existing)]
post_tool_use.append(entry)

hooks["PostToolUse"] = post_tool_use
data["hooks"] = hooks

parent_dir = os.path.dirname(settings_path)
if parent_dir:
    os.makedirs(parent_dir, exist_ok=True)
with open(settings_path, "w") as handle:
    json.dump(data, handle, indent=2)
    handle.write("\n")

print(f"Wrote {settings_path}")
PY
}

install_app "${app_source}"
install_cli
install_hook

claude_settings_path=""
if [[ "${WITH_CLAUDE}" == "true" ]]; then
  if [[ "${CLAUDE_SCOPE}" == "global" ]]; then
    claude_settings_path="${HOME}/.claude/settings.json"
  else
    claude_settings_path="$(pwd)/.claude/settings.json"
  fi
  configure_claude_settings "${claude_settings_path}" "${HOME}/.marginalia/hooks/post-write.sh" "${HOOK_MODE}"
fi

log "Install complete."
if [[ -n "${claude_settings_path}" ]]; then
  log "Claude hook configured at ${claude_settings_path}."
else
  log "Next: run 'marginalia init' in your project to install the Claude hook."
fi
log "Optional: run 'marginalia smoke-test' to verify end-to-end."
