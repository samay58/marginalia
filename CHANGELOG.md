# Changelog

All notable changes to Marginalia.

## [0.3.0] - 2026-12-09

### Added

- **GFM Markdown rendering**: wired `@milkdown/preset-gfm` for tables, strikethrough, and task lists, with dynamic measure (`68ch` prose, `940px` for wide tables) and plain-text diff baseline support for table separator rows.
- **Quiet editorial redline palette**: distinct WCAG AA light and dark colors for insertions (green), deletions (red strikethrough), replacements (red-to-green pairs), annotated spans (warm amber), and UI selection / primary action (quiet lilac).
- **Symmetrical sidebar toggles and unified Focus mode**: subtle left (`⌘\`) and right (`⌘⇧R`) toolbar buttons in `TopBar` backed by one panel state; closing both panels switches the segmented control to Focus and reopening either returns to Review.
- **Full keyboard navigation**: `⌘\`, `⌘⇧F`, `⌘1`/`⌘2`/`⌘3` pane focus, `↑`/`↓`/`j`/`k` + `Enter` inside the left changes rail, and grouped plain-English shortcut descriptions in `HelpSheet`.
- **Native macOS vibrancy**: enabled `NSVisualEffectView` (`NSVisualEffectMaterial::Sidebar`) on window chrome and sidebars while keeping the central manuscript opaque and high-contrast.
- **Quick-dismiss auto-snooze and CLI controls**: closing an automatic review within 8 seconds with no changes pauses automatic popups for 45 minutes (`marginalia snooze [minutes]` and `marginalia wake` share the same state; explicit `<!-- REVIEW -->` and manual launches bypass and clear snooze).
- **Broader smart gating**: automatic matching now includes exact `draft.md` alongside `*-draft.md` (>=400 prose words), and automatically suppresses hook launches in headless, SSH, CI, subagent, or `MARGINALIA_DISABLE=1` environments.

### Changed

- Removed the left-sidebar accent ribbon (`.near-cursor::before`) in favor of a soft lilac selected surface and 1px inset ring.
- Removed redundant CSS `backdrop-filter` from docked chrome surfaces so Metal-backed vibrancy composites once; kept CSS blur only on floating overlays.
- Memoized `buildTextMap(doc)` with a `WeakMap` keyed by immutable ProseMirror docs, throttled `updateLineNumber` via `requestAnimationFrame` with anchor/line guards, derived `trivialChangeCount` from `trivialChanges`, and replaced linear target scans in `railGroups` with an O(1) `Map`.
- Updated `scripts/install.sh` to remove its temporary `.bak` bundle after a verified app swap.
- Rewrote `README.md`, `docs/hooks.md`, and `docs/README.md` in plain English with a redline loop diagram and tool differentiation table.

### Removed

- Legacy `scripts/smoke-hook.sh` (superseded by `marginalia smoke-test`).

## [0.2.1] - 2026-12-09

### Fixed

- Typing debounce in `review-session.js` no longer bypasses the 120ms timer on every keystroke (`documentEpoch` decoupled from `diffResult`).
- Switching files or finalizing within 120ms of the last edit now cancels stale timers and flushes pending plain-text diffs before writing the bundle.
- Prevented duplicate Milkdown mounts on initialization and added reactive `diffResult` decoration updates so recovered sessions render highlights immediately.
- Fixed gutter note marker vertical drift while scrolling long drafts and resolved exact ProseMirror block positions when clicking rail items.
- Fixed compact-mode bare clicks on inserted text stealing focus into the popover; bare clicks stay editable while deletions and `⌥`-clicks open the popover.
- Made stale-note reattachment reachable via explicit `Reattach` mode and cleared stale `targetId` when reanchoring without a replacement target.
- Fixed repeat `⌘/` wiping in-progress composer drafts, `⌘⇧R` no-oping in Focus mode, popover edge clamping against TopBar/StatusBar, and in-flight autosave close races.
- Resolved relative file paths in `marginalia open ./draft.md` before macOS `open -W` launches with `/` working directory.

### Changed

- Ergonomics & polish: `⌘]` / `⌘[` edit stepping, modal focus traps + focus return on close, `inert` background behind modals, `Finishing…` button state, visible inline error banner, sub-200ms ease-out motion, origin-aware popovers, tactile press states, WCAG AA light-mode `--ink-3` contrast, raised dark-mode active segment pill, `0px`-aligned rail/rationale headers, and `before → after` replacement excerpts.
- Anti-frivolous hook gating built into `hooks/post-write.sh`: requires 400+ prose words for `*-draft.md` `Write`s or explicit `<!-- REVIEW -->`, ignores routine `Edit`s, honors `<!-- NO-REVIEW -->`, skips scratch/tmp/archive dirs for auto-matches, and enforces a 30-minute per-file cooldown.
- Removed `jq` / Homebrew dependency across hook, CLI, and checks (uses macOS `python3`).
- Installer selects architecture-matching DMGs (`arm64` / `x86_64` / `universal`), falls back to `~/Applications` without `sudo` on non-admin Macs, clears Gatekeeper quarantine, and adds `marginalia doctor`.
- Aligned the marketing site with the quiet monochrome `v0.2.0+` design and `3.1` / `1.1` bundle schemas.

## [0.2.0] - 2026-09-25

### Changed

- New quiet monochrome interface: native window controls, one sans (IBM Plex Sans, bundled), hairline structure, one accent for the primary action and insertions, light and dark mode.
- Clicking inserted text now selects that edit and keeps the caret, so rationales can be added to any new edit.
- ⌘/ explains the selected edit, and opens the rationale panel if it is hidden.
- Escape closes the open layer first (help, popover, references, composer, notes) and only finishes the review when nothing is open.
- `summary_for_agent.md` rewritten: each reason appears once, deletions and insertions are labelled correctly, and unexplained edits are listed.
- Review targets and change groups became the identity layer for rationales (bundle format `3.1`, provenance `1.1`).
- Focus mode hides the change list and rationale panel. The status bar shows edit and rationale counts, save state and clickable shortcuts.
- Added a content security policy and a check that every CSS variable read is defined. `pnpm run verify` runs every check.
- Replaced always-live annotation behavior with an explicit compose flow on desktop.
- Reworked saved-note anchoring around durable annotation records and conservative remapping.
- Marked ambiguous note remaps as stale instead of silently moving them.
- Simplified the right-side review surface into a single rationale workflow.
- Preserved in-progress rationale drafts in recovery snapshots.
- Added annotation-specific regression coverage.
- Reorganized docs into a canonical `docs/` tree and archived older handoff/spec material.

### Removed

- Tone and slop lint, DialKit layout tuning, and the density toggle.

### Fixed

- The hook no longer runs `pnpm tauri build` when it cannot find the app.

## [0.1.2] - 2026-01-26

### Changed

- Default bundle output moved to `~/.marginalia/bundles/`.
- Claude Code hook triggers became generic: `*-draft.md` or `<!-- REVIEW -->`.
- Public docs were scrubbed for release.

## [0.1.1] - 2026-01-26

### Added

- `--bundle-dir`, `--out`, and `--principles` CLI flags.
- `marginalia init` and `marginalia smoke-test`.
- WRITING.md rule matching and tone-lint summaries.
- `changes.patch` and hook smoke tooling.

### Fixed

- Inline diff rendering and editor click behavior.
- Bundle generation for notes-only sessions.
- Highlight persistence during editing.
- Hook launch and dev-window startup issues.

## [0.1.0] - 2026-01-19

### Added

- Initial Tauri + Svelte review app.
- Milkdown-based manuscript editor.
- Structured diff generation.
- Change-bound annotations.
- Claude Code hook integration.
