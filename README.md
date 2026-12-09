# Marginalia

Marginalia is a disposable macOS review app for agent-written drafts.

It opens when a draft hits disk, lets you edit inline, captures short rationales only when they matter, then returns a clean bundle the agent can use immediately.

![Marginalia desktop review surface](docs/assets/review-ui.png)

_Desktop review surface: change rail, manuscript editor, and focused rationale column._

## Why it exists

The normal loop is lossy:

1. The agent writes a draft.
2. You edit it somewhere else.
3. You explain those edits back to the agent.
4. The agent guesses what to repeat.

Marginalia removes the translation step. Your edits become the feedback channel.

## What it does

- Opens one markdown file in a native review window.
- Shows a stable change rail, a manuscript editor, and a focused rationale surface.
- Computes diffs from rendered plain text so edits read like editorial changes, not character noise.
- Lets you add change-bound rationales with `⌘/` and session notes with `⌘G`.
- Persists recovery snapshots and marks ambiguous note remaps as stale instead of silently moving them.
- Writes a 7-file review bundle on close.

## Install

macOS only. No Homebrew packages required.

```bash
curl -fsSL https://raw.githubusercontent.com/samay58/marginalia/main/scripts/install.sh | bash -s -- --with-claude --global
```

This downloads the matching DMG for your Mac architecture, installs `Marginalia.app` (into `/Applications`, or `~/Applications` on non-admin Macs), puts `marginalia` on your `PATH`, and configures the Claude Code hook. Verify anytime with:

```bash
marginalia doctor
```

## Hook setup

Marginalia is designed to open only for drafts that deserve review, and never interrupt routine edits:

- **Long-form drafts**: a `Write` to `*-draft.md` with at least 400 words of prose (frontmatter, code fences, and HTML comments excluded; configurable via `MARGINALIA_MIN_WORDS`).
- **Explicit opt-in**: any markdown file containing `<!-- REVIEW -->` (on `Write`, or newly inserted via `Edit`).
- **Anti-loop protection**: routine `Edit` calls never spawn the app, a 30-minute per-file cooldown (`MARGINALIA_COOLDOWN_MINUTES`) prevents re-triggering while the agent applies your feedback, `<!-- NO-REVIEW -->` always suppresses review, and automatic `*-draft.md` matching skips `/tmp`, `scratchpad`, `_archive`, and hidden directories.

Switch hook scope or mode anytime:

```bash
marginalia init --global          # blocking (default)
marginalia init --global --async  # non-blocking, queued
marginalia init --project         # current repo only
```

If your CLI supports post-write hooks, call `marginalia open <file> --out <status-path>` and feed the resulting `summary_for_agent.md` back into the agent. See [docs/hooks.md](docs/hooks.md) for Claude/Codex adapter notes.

## Usage

Open a file directly:

```bash
marginalia open ./draft.md
```

Open with explicit bundle and status output paths:

```bash
marginalia open ./draft.md \
  --bundle-dir ~/.marginalia/bundles \
  --out /tmp/marginalia.status.json
```

Optional writing principles:

```bash
marginalia open ./draft.md --principles ~/WRITING.md
```

## Bundle contract

Bundles are written to:

`~/.marginalia/bundles/[timestamp]_[filename]/`

Each bundle contains:

- `original.md`
- `final.md`
- `changes.json`
- `annotations.json`
- `changes.patch`
- `provenance.json`
- `summary_for_agent.md`

`summary_for_agent.md` is the primary agent input. The other files exist for exactness, automation, and debugging.

Current schema markers:

- `changes.json.bundle_format_version = "3.1"`
- `annotations.json.schema_version = "3.1"`
- `provenance.json.schema_version = "1.1"`

## Shortcuts

| Key | Action |
| --- | --- |
| Click an edit | Select it, in the text or the change list (`⌥`-click an insertion to select without moving the cursor) |
| `⌘ [` / `⌘ ]` | Jump to previous / next edit |
| `⌘ /` | Explain the selected edit, or the one nearest the cursor |
| `⌘ ⇧ R` | Show or hide the rationale panel |
| `⌘ G` | Session notes for the whole draft |
| `⌘ ⇧ O` | References |
| `⌘ O` | Open a different draft |
| `⌘ Z` / `⌘ ⇧ Z` | Undo / redo |
| `Esc` | Close the open panel; with nothing open, finish the review |
| `⌘ Enter` | Finish the review and write the bundle |

## Development

```bash
pnpm install
pnpm tauri dev
pnpm run verify
```

Notes:

- `pnpm dev` serves the marketing site.
- `pnpm tauri dev` runs the desktop review app at `/review`.
- `pnpm tauri:build:app` builds the `.app`.
- `pnpm tauri:build:dmg` builds the DMG release artifact.

## Docs

- [docs/README.md](docs/README.md)
- [docs/architecture.md](docs/architecture.md)
- [docs/reliability.md](docs/reliability.md)
- [docs/maintainers/release.md](docs/maintainers/release.md)

## License

MIT
