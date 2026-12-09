# Hook Adapter Contract

Marginalia integrates with agent CLIs through one stable command:

```bash
marginalia open <file> --out <status-path>
```

The caller decides when to invoke Marginalia. Marginalia owns the review window, diff capture, and 7-file bundle.

## Status file

Marginalia writes JSON to `--out`:

```json
{
  "status": "reviewed",
  "changes_made": true,
  "bundle_path": "/Users/me/.marginalia/bundles/2026-12-09_14-30-00_memo-draft",
  "session_duration_seconds": 92
}
```

When `bundle_path` is present, feed this file back into the agent:

```text
<bundle_path>/summary_for_agent.md
```

The bundle also contains `final.md` (the exact revised draft), `changes.json`, `annotations.json`, `changes.patch`, `original.md`, and `provenance.json`.

## Claude Code

The bundled `hooks/post-write.sh` is a Claude Code `PostToolUse` adapter (`Write|Edit`). It:

- **Triggers** on `Write` to `draft.md` or `*-draft.md` with at least 400 prose words (`MARGINALIA_MIN_WORDS`, excluding frontmatter, code blocks, and HTML comments), or on any markdown file containing `<!-- REVIEW -->` (on `Write`, or newly added via `Edit`).
- **Skips** `<!-- NO-REVIEW -->`, routine `Edit` calls, scratch/tmp/archive/hidden directories for automatic matches, and files reviewed within the last 30 minutes (`MARGINALIA_COOLDOWN_MINUTES`).
- **Skips headless runs** when `MARGINALIA_DISABLE=1`, over SSH (`SSH_CONNECTION`/`SSH_TTY`), in CI (`CI=1`), or inside subagents (`CLAUDE_SUBAGENT`/`CODEX_SUBAGENT`).
- **Auto-snoozes on quick dismiss**: if an automatic review closes within 8 seconds (`MARGINALIA_QUICK_DISMISS_SECONDS`) with `changes_made: false`, it writes `~/.local/state/marginalia/snooze-until` for 45 minutes (`MARGINALIA_SNOOZE_MINUTES`). Explicit `<!-- REVIEW -->` and manual launches always bypass and clear snooze. You can also run `marginalia snooze [minutes]` or `marginalia wake`.
- **Queues concurrent runs** so only one Marginalia window opens at a time.
- **Returns structured hook context** telling Claude to read `summary_for_agent.md`.

Install globally or per project:

```bash
marginalia init --global
marginalia init --global --async   # non-blocking, queued
marginalia init --project
```

## Codex and Gemini CLI

Keep adapters for other agent CLIs thin and runtime-neutral. Any post-write hook or wrapper script can run Marginalia without `jq` using macOS `python3`:

```bash
status_path="$(mktemp -t marginalia-status.XXXXXX.json)"
marginalia open "$WRITTEN_FILE" --out "$status_path"
bundle_path="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("bundle_path") or "")' "$status_path")"
if [ -n "$bundle_path" ]; then
  printf 'Reviewed in Marginalia. Read %s/summary_for_agent.md and revise from final.md.\n' "$bundle_path"
fi
rm -f "$status_path"
```

Do not put agent-specific assumptions into Marginalia's bundle schema.

## Rex terminal integration

In [Rex](https://github.com/samay58/rex), you can bind a hotkey (such as `⌃⌘M` -> `rex do redline`) that resolves the newest `.md` file path from the focused pane, launches `marginalia open <file> --out <status-path>` in the background, and pastes `Reviewed in Marginalia. Read <bundle_path>/summary_for_agent.md and revise from final.md.` back into the originating pane (without auto-Enter) when you finish. This gives Claude Code, Codex, and Antigravity the same one-keystroke redline round-trip without needing per-agent hook plugins.
