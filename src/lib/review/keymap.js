// Single source of truth for the keyboard shortcuts sheet and status bar hints.
// Bindings live in handleKeydown in src/routes/review/+page.svelte and ChangeRail.svelte.

export const SHORTCUT_GROUPS = [
  {
    id: 'navigate',
    title: 'Navigate',
    items: [
      { id: 'nextEdit', keys: '⌘]', label: 'Next edit', help: 'Next edit' },
      { id: 'prevEdit', keys: '⌘[', label: 'Previous edit', help: 'Previous edit' },
      { id: 'railStep', keys: '↑ / ↓', label: 'Step edits', help: 'Step edits in sidebar' },
      { id: 'railJump', keys: '↩', label: 'Jump to edit', help: 'Jump to selected edit' },
      { id: 'focusPane', keys: '⌘1 / 2 / 3', label: 'Focus pane', help: 'Focus changes, draft, notes' },
    ],
  },
  {
    id: 'annotate',
    title: 'Annotate',
    items: [
      { id: 'rationale', keys: '⌘/', label: 'Add note', help: 'Add note to edit' },
      { id: 'notes', keys: '⌘G', label: 'Draft notes', help: 'Overall draft notes' },
      { id: 'undo', keys: '⌘Z', label: 'Undo', help: 'Undo (⌘⇧Z redo)' },
    ],
  },
  {
    id: 'view',
    title: 'View',
    items: [
      { id: 'toggleRail', keys: '⌘\\', label: 'Changes', help: 'Toggle changes sidebar' },
      { id: 'rationalePanel', keys: '⌘⇧R', label: 'Notes panel', help: 'Toggle notes panel' },
      { id: 'focusMode', keys: '⌘⇧F', label: 'Focus mode', help: 'Focus mode' },
      { id: 'references', keys: '⌘⇧O', label: 'References', help: 'References' },
    ],
  },
  {
    id: 'session',
    title: 'Session',
    items: [
      { id: 'open', keys: '⌘O', label: 'Open', help: 'Open another draft' },
      { id: 'done', keys: '⌘↩', label: 'Finish', help: 'Finish review' },
      { id: 'escape', keys: 'Esc', label: 'Close', help: 'Close panel, or finish' },
    ],
  },
];

export const SHORTCUTS = SHORTCUT_GROUPS.flatMap((group) => group.items);

/** @param {string[]} ids */
export function pickShortcuts(ids) {
  return SHORTCUTS.filter((shortcut) => ids.includes(shortcut.id));
}
