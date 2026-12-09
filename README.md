<p align="left">
  <img src="docs/assets/logo.png" alt="Marginalia" width="64" height="64" />
</p>

# Marginalia

Marginalia is a disposable macOS redline editor for agent-written drafts.

When an agent writes a real draft, Marginalia opens a calm reading window. You edit the prose directly, attach short notes only where the reason matters, press `Esc`, and the app hands the agent a 7-file review bundle containing the exact final text, every diff, and each change-bound rationale.

![Marginalia desktop review surface](docs/assets/review-ui.png)

_Three-pane review surface: changes rail, manuscript editor, and rationale column._

## The redline loop

```text
  Agent writes draft (*-draft.md, draft.md, or <!-- REVIEW -->)
        │
        ▼
  Marginalia opens on native macOS vibrancy chrome
        │  • Edit inline (green insert, red delete, amber noted)
        │  • Press ⌘/ to explain why an edit matters
        │  • Press Esc when done
        ▼
  7-file bundle written to ~/.marginalia/bundles/<timestamp>_<name>/
        │  • final.md (your exact words)
        │  • summary_for_agent.md (grouped edits + rationales + session notes)
        ▼
  Agent reads summary_for_agent.md and revises from final.md
```

## Why Marginalia exists

Reviewing long-form writing in a chat box breaks down fast. You either retype paragraphs into chat instructions, or edit the file yourself and then write a second message explaining what you changed and why.

Marginalia makes your inline edits the feedback channel. You fix the sentence once, add a five-word note with `⌘/` only if the agent needs the rule behind the change, and close the window.

### How it differs from other review tools

| Tool | Best for | What it returns to the agent | Where it falls short on prose |
| --- | --- | --- | --- |
| Chat back-and-forth | Quick directional nudges | Free-text instructions | Agent rewrites sentences you wanted left alone; high translation tax |
| Git diff viewers | Inspecting code hunks | Raw line diffs | Read-only or line-oriented; noisy for paragraph edits and no rationale binding |
| Terminal annotators (`plannotator-tui`, etc.) | Fast comments on replies, plans, or code diffs | Line comments and approve/reject | Built for commenting in place, not rewriting prose with live redlines |
| **Marginalia** | **Deep prose editing on real drafts** | **Exact `final.md` + grouped diff + change-bound rationales (`summary_for_agent.md`)** | **Overkill for 10-line notes (which the hook ignores by default)** |

## What it does

- **Built for human eyes**: IBM Plex Sans, `68ch` editorial measure for prose, and dynamic expansion up to `940px` for wide GitHub Flavored Markdown (GFM) tables and code blocks.
- **Quiet redline color system**: emerald green for insertions, crimson red with strikethrough for deletions, red-to-green pairs for replacements, warm amber for annotated spans, and quiet lilac reserved strictly for selection and the primary button. Both light and dark modes pass WCAG AA contrast.
- **Native macOS vibrancy**: single-pass native macOS `NSVisualEffectView` on window chrome and sidebars, with an opaque, high-contrast manuscript sheet in the center.
- **Unified Focus and sidebar controls**: left (`⌘\`) and right (`⌘⇧R`) toolbar toggles stay in sync with the `Review | Focus` segmented control (`⌘⇧F`). Closing both panels enters Focus; opening either returns to Review and remembers your layout.
- **Durable rationales**: `⌘/` binds a short note to the exact edit or replacement group. If you keep editing and a note's target disappears, Marginalia marks it stale instead of silently moving it.
- **Crash-safe snapshots**: autosaves in-progress edits, rationales, and notes so an accidental close offers Resume.

## Install

macOS only. Uses built-in `python3`; no Homebrew packages required.

```bash
curl -fsSL https://raw.githubusercontent.com/samay58/marginalia/main/scripts/install.sh | bash -s -- --with-claude --global
```

This downloads the matching DMG for your Mac architecture, installs `Marginalia.app` into `/Applications` (or `~/Applications` on non-admin Macs), clears Gatekeeper quarantine, installs the `marginalia` CLI, and wires the Claude Code hook. Verify anytime:

```bash
marginalia doctor
```

## Smart triggers and zero-friction snooze

Marginalia stays out of your way until a real draft hits disk:

- **Long-form drafts**: `Write` to `draft.md` or `*-draft.md` with at least 400 words of prose (frontmatter, code blocks, and HTML comments excluded; override with `MARGINALIA_MIN_WORDS`).
- **Explicit opt-in**: any markdown file containing `<!-- REVIEW -->` (on `Write`, or newly added via `Edit`).
- **Anti-loop guards**: routine `Edit` calls never spawn the app; a 30-minute per-file cooldown (`MARGINALIA_COOLDOWN_MINUTES`) stops re-opening while the agent applies your edits; `<!-- NO-REVIEW -->` always suppresses review; automatic draft matching skips `/tmp`, `scratchpad`, `_archive`, `.claude`, `.git`, and `node_modules`.
- **Headless guard**: automatically skips when `MARGINALIA_DISABLE=1`, over SSH, in CI, or inside subagents (`CLAUDE_SUBAGENT` / `CODEX_SUBAGENT`).
- **Quick-dismiss auto-snooze**: if Marginalia opens automatically and you press `Esc` within 8 seconds without editing, it pauses automatic popups for 45 minutes (`MARGINALIA_SNOOZE_MINUTES`). Explicit `<!-- REVIEW -->` and manual launches always bypass and clear snooze.

Control snooze manually anytime:

```bash
marginalia snooze      # pause automatic popups for 45 minutes
marginalia snooze 90   # pause for 90 minutes
marginalia wake        # resume automatic popups immediately
```

Switch Claude Code hook scope or mode:

```bash
marginalia init --global          # blocking (default)
marginalia init --global --async  # non-blocking, queued
marginalia init --project         # current repo only
```

## Multi-agent and Rex integration

Marginalia talks to any agent CLI through one command:

```bash
marginalia open ./draft.md --out /tmp/marginalia.status.json
```

- **Claude Code**: handled automatically by `hooks/post-write.sh` (`PostToolUse` on `Write|Edit`).
- **Codex and Gemini CLI**: call `marginalia open <file> --out <status-path>` in your post-write hook or shell wrapper and pass `<bundle_path>/summary_for_agent.md` back to the agent. See [docs/hooks.md](docs/hooks.md).
- **Rex terminal**: bind `rex do redline [path=<file>]` to `⌃⌘M` to open the active pane's newest markdown file in Marginalia and paste the `summary_for_agent.md` handoff line back into Claude, Codex, or Antigravity when you press `Esc`.

## Usage

Open a file directly:

```bash
marginalia open ./draft.md
```

Open with explicit bundle, status, and writing-rules paths:

```bash
marginalia open ./draft.md \
  --bundle-dir ~/.marginalia/bundles \
  --out /tmp/marginalia.status.json \
  --principles ~/WRITING.md
```

## Bundle contract

Bundles are written to `~/.marginalia/bundles/[timestamp]_[filename]/` with 7 files:

- `original.md`: draft before review
- `final.md`: exact draft after your edits
- `changes.json`: structured diff and review targets (`bundle_format_version = "3.1"`)
- `annotations.json`: change-bound rationales (`schema_version = "3.1"`)
- `changes.patch`: unified diff patch
- `provenance.json`: session metadata and timing (`schema_version = "1.1"`)
- `summary_for_agent.md`: primary agent input (session notes, grouped edits with rationales, and unexplained edits)

## Shortcuts

### Navigate

| Key | Action |
| --- | --- |
| `⌘ ]` / `⌘ [` | Next / previous edit |
| `⌘ 1` / `⌘ 2` / `⌘ 3` | Focus changes / draft / notes |
| `↑` `↓` or `j` `k` + `↩` | Step changes in left sidebar, jump to draft |
| Click / `⌥`-click | Select edit (`⌥`-click an insertion to select without moving the cursor) |

### Annotate

| Key | Action |
| --- | --- |
| `⌘ /` | Add or edit note on selected edit |
| `⌘ G` | Open session notes for whole draft |
| `⌘ Z` / `⌘ ⇧ Z` | Undo / redo |

### View

| Key | Action |
| --- | --- |
| `⌘ \` | Show or hide changes sidebar |
| `⌘ ⇧ R` | Show or hide notes panel |
| `⌘ ⇧ F` | Toggle Focus mode |
| `⌘ ⇧ O` | Open reference files |

### Session

| Key | Action |
| --- | --- |
| `⌘ O` | Open another draft |
| `⌘ ↩` | Finish review and write bundle |
| `Esc` | Close open panel, or finish review |

## Development

```bash
pnpm install
pnpm tauri dev
pnpm run verify
```

- `pnpm dev` serves the marketing site.
- `pnpm tauri dev` runs the desktop review app at `/review`.
- `pnpm tauri:build:app` builds `Marginalia.app`.
- `pnpm tauri:build:dmg` builds the DMG release artifact.

## Docs

- [docs/README.md](docs/README.md)
- [docs/architecture.md](docs/architecture.md)
- [docs/reliability.md](docs/reliability.md)
- [docs/hooks.md](docs/hooks.md)
- [docs/maintainers/release.md](docs/maintainers/release.md)

## License

MIT
