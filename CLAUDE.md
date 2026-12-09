# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Product shape

Marginalia is a disposable macOS review surface for agent-written drafts:

1. a hook notices a draft file,
2. the app opens,
3. the user edits inline and optionally saves rationales,
4. the app writes a 7-file bundle,
5. the agent reads `summary_for_agent.md`.

The desktop review model is a three-pane layout: change rail (left), manuscript editor (center), rationale surface (right). Compact layouts swap the rationale column for a popover.

Selecting an edit is browse mode. Composing a rationale is explicit (button or `Cmd+/`).

## Commands

```bash
pnpm install
pnpm dev              # marketing site only (localhost:1420)
pnpm tauri dev        # desktop review app at /review (requires Rust toolchain)
pnpm tauri:build:app  # build .app bundle
pnpm tauri:build:dmg  # build DMG release artifact
```

Validation (run before shipping):

```bash
pnpm run verify   # every check:* script, svelte-check, then the production build
```

Each `check:*` script is a standalone regression test in `scripts/`. `pnpm run check` is Svelte type checking, not a test runner.

## Tech stack

- **Frontend**: SvelteKit 5 (Svelte 5 runes), adapter-static in SPA mode (no SSR)
- **Desktop shell**: Tauri 2 (Rust). The Rust layer is intentionally thin: file I/O, bundle persistence, CLI arg parsing, window lifecycle. All review logic lives in the frontend.
- **Editor**: Milkdown (ProseMirror-based markdown editor)
- **Diffing**: `diff-match-patch` on rendered plain text, not raw markdown
- **Theme**: quiet monochrome. Tokens live in `src/lib/theme/tokens.css` (alpha-black ink ladder, hairlines, one lilac accent used for the primary action and insertions, light and dark via `prefers-color-scheme`). Shared `.btn`, `.field` and `kbd` styles live in `src/app.css`. No bevels, no serif display, no mono UI text.
- **Fonts**: IBM Plex Sans only, bundled via `@fontsource/ibm-plex-sans` in `src/routes/+layout.svelte`, so the app makes no network requests.
- **Window**: native macOS traffic lights over an overlay title bar (`titleBarStyle: Overlay`, `trafficLightPosition` in `tauri.conf.json`). `TopBar` is the drag region.

## Architecture

### Route structure

Two route groups under `src/routes/`:

- `(marketing)/+page.svelte` serves the landing page at `/`
- `review/+page.svelte` serves the desktop review app at `/review`

The root layout (`+layout.svelte`) sets `data-marginalia-mode` to `review` or `site` based on the current path. Tauri's window config points directly at `/review`.

### Core data flow

1. Rust reads the markdown file and exposes it via Tauri commands.
2. The frontend stores the canonical review session in `src/lib/stores/review-session.js`.
3. Typing updates `editedPlainText` immediately, increments `documentEpoch`, and marks the diff pending. Expensive derived stores read from `debouncedEditedPlainText`, which lags by ~120ms to batch keystrokes.
4. Diffing runs on the plain-text projections (what the user actually sees), not raw markdown.
5. Review targets are the identity layer. Diffs and change groups are views over document snapshots.
6. Annotations attach to durable review targets and resolve using a conservative policy: exact match, heuristic reattachment, or stale.
7. On finalize, the frontend generates the bundle and Rust persists it to disk.

### Primary files

- `src/routes/review/+page.svelte`: app orchestration, recovery, keyboard shortcuts, selection/composer state, bundle finalization
- `src/lib/stores/review-session.js`: document state, epochs, target state, rationale drafts, debounced diff chain, trivial/substantive change split
- `src/lib/utils/diff.js`: stable text diff with ID retention across edits
- `src/lib/utils/review-targets.js`: durable review targets, change groups, target resolution, rationale drafts
- `src/lib/utils/annotations.js`: annotation records, target metadata, reattachment scoring, stale resolution
- `src/lib/utils/diff-render-state.js`: diff snapshot hashes and render update decisions
- `src/lib/utils/bundle.js`: bundle generation (format `3.1`)
- `src/lib/components/Editor.svelte`: Milkdown host, persistent note markers from resolved annotations
- `src/lib/components/ChangeRail.svelte`: left-side change index over change groups. Substantive groups shown with type icons; trivial edits collapsed at the bottom.
- `src/lib/components/AnnotationColumn.svelte`: desktop rationale panel. Flex sibling of the manuscript; ⌘⇧R hides it.
- `src/lib/components/AnnotationEditor.svelte`: rationale compose UI (excerpt preview, textarea, Remove / Cancel / Save)
- `src/lib/components/AnnotationPopover.svelte`: compact-layout rationale UI
- `src/lib/components/shell/`: `TopBar` (file name, Review/Focus switch, help, Done), `StatusBar` (counts, save state, clickable shortcut hints), `HelpSheet`
- `src/lib/review/keymap.js`: the one shortcut table the help sheet and status bar read. Bindings live in `handleKeydown` in the review page.
- `src-tauri/src/lib.rs`: native file/bundle I/O, CLI parsing, window commands
- `src-tauri/.cargo/config.toml`: forces Apple's `/usr/bin/cc` as the Rust linker, bypassing the Playbit toolchain's `ld64.lld`, which can't resolve the macOS SDK

### Annotation model

- `reviewTargets` is the durable identity layer for change, change group, range, semantic, and global feedback.
- `annotations` is an array of stable records, not a map keyed by change ID.
- Each record stores target metadata: target ID, target kind, prior change ID, excerpt, line context, block key, target snapshot, and resolution metadata.
- Resolution is conservative: exact match first, heuristic reattachment second, otherwise `stale`.
- Stale notes must never silently drift to a new edit.

### Session lifecycle

- Sessions begin when a file is loaded. Autosave snapshots go to `~/.marginalia/sessions/`.
- Recovery restores: content, plain-text projections, saved annotations, selection state, general notes, in-progress rationale drafts.
- Finalizing writes a bundle and clears the active session marker.

## Change classification

Changes are split into two tiers:

- **Substantive**: more than one word, not punctuation-only. Shown prominently in the change rail with type icons (`+` insert, `-` delete, `~` replace) and the actual text.
- **Trivial**: one word or fewer, or punctuation-only. Collapsed into an expandable "N minor edits" summary at the bottom of the rail.

Both tiers are still visible in the editor inline and included in the bundle output. The classification only affects the rail.

## Removed features

Slop/lint matching (tone violations, WRITING.md ban patterns, `lint.js`, `tone-lint.js`, `milkdown-slop-plugin`, the summary's "Tone & Slop Flags" section) was removed. The `writingRuleMatcher` for auto-tagging annotations with matched rules is kept.

The v2 "clunky" retro chrome (navy title bars, bevels, keycaps, serif manuscript) and DialKit layout tuning were removed in favour of the quiet monochrome theme.

## Important behavior contracts

- Diffs are computed from rendered plain text, not raw markdown.
- Whitespace-only changes are filtered from the visible review surface.
- Clicking inserted text selects that change and still places the caret, so inserted text stays editable (`⌥`-click selects an insertion without moving the caret and opens the compact popover). Only deletion widgets intercept bare clicks.
- `⌘]` and `⌘[` step through edits in document order in browse mode.
- Escape closes the topmost layer (help, popover, references, stale-reattach mode, composer, session notes). With nothing open it finishes the review.
- Selecting an edit must not focus or reopen the rationale composer.
- Saved manuscript markers are keyed by stable annotation IDs and grouped by block, not mutable geometry buckets.

## Bundle contract

Bundles are written to `~/.marginalia/bundles/[timestamp]_[filename]/`.

Contents:

- `original.md`, `final.md`
- `changes.json` (format `3.1`), `annotations.json` (schema `3.1`)
- `changes.patch`
- `provenance.json` (schema `1.1`)
- `summary_for_agent.md` (primary agent input)

## Hook system

`hooks/post-write.sh` is a Claude Code post-write hook with single-instance queueing.

Trigger rules (default):
- `Write` to `*-draft.md` with >= 400 prose words (`MARGINALIA_MIN_WORDS`, frontmatter/code/comments excluded; skips `/tmp`, `scratchpad`, `_archive`, hidden dirs)
- `Write` to a file containing `<!-- REVIEW -->`, or an `Edit` that newly inserts `<!-- REVIEW -->`
- `<!-- NO-REVIEW -->` always suppresses review; routine `Edit` calls never trigger; 30-minute per-file cooldown (`MARGINALIA_COOLDOWN_MINUTES`)
- `MARGINALIA_REVIEW_REGEX` env var overrides default word/path/cooldown gates

Key env vars: `MARGINALIA_REVIEW_MODE` (sync/async), `MARGINALIA_MIN_WORDS`, `MARGINALIA_COOLDOWN_MINUTES`, `MARGINALIA_STATE_DIR`, `MARGINALIA_QUEUE_DIR`, `MARGINALIA_BIN_OVERRIDE`.

The hook enqueues requests and processes them one at a time. It writes a status JSON, then emits a hook response directing the agent to read `summary_for_agent.md`.

## Environment notes

- Vite dev server is hardcoded to port `1420` (Tauri expects it).
- `src-tauri/tauri.conf.json` uses `"closable": true`; close interception happens in `+page.svelte` via `onCloseRequested`.
- Version bumps must stay aligned across `package.json`, `src-tauri/Cargo.toml`, and `src-tauri/tauri.conf.json`.

## Docs

- `docs/README.md`: user-facing overview
- `docs/architecture.md`: canonical implementation doc
- `docs/reliability.md`: behavior contracts and validation runbook
- `docs/maintainers/release.md`: release checklist
- `docs/design/`: design exploration references
