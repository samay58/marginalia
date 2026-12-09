<script>
  import { summarizeText } from '../utils/text.js';

  /**
   * @typedef {import('../utils/diff.js').Change} Change
   */

  /** @type {{ changes?: Change[], groups?: any[], trivialChanges?: Change[], trivialCount?: number, annotationChangeIds?: Set<string>, annotationTargetIds?: Set<string>, annotationCount?: number, selectedChangeId?: string | null, selectedTargetId?: string | null, onSelectChange?: (change: Change, x: number, y: number) => void, onSelectGroup?: (group: any, x: number, y: number) => void, onJumpToEditor?: () => void }} */
  let {
    changes = [],
    groups = [],
    trivialChanges = [],
    trivialCount = 0,
    annotationChangeIds = new Set(),
    annotationTargetIds = new Set(),
    annotationCount = 0,
    selectedChangeId = null,
    selectedTargetId = null,
    onSelectChange = () => {},
    onSelectGroup = () => {},
    onJumpToEditor = () => {},
  } = $props();

  let trivialExpanded = $state(false);
  /** @type {HTMLElement | null} */
  let railEl = $state(null);

  const sortedChanges = $derived.by(() =>
    [...changes].sort((left, right) => left.editedOffset - right.editedOffset)
  );

  const sortedGroups = $derived.by(() => {
    if (groups?.length) {
      return [...groups].sort(
        (left, right) =>
          (left.descriptor?.editedOffsetStart ?? left.changes?.[0]?.editedOffset ?? 0) -
          (right.descriptor?.editedOffsetStart ?? right.changes?.[0]?.editedOffset ?? 0)
      );
    }
    return sortedChanges.map((change) => ({
      id: change.id,
      kind: 'single',
      changeIds: [change.id],
      changes: [change],
      descriptor: {
        afterExcerpt: change.type === 'insertion' ? change.text : '',
        beforeExcerpt: change.type === 'deletion' ? change.text : '',
        lineStart: change.location?.line ?? 1,
      },
    }));
  });

  const sortedTrivial = $derived.by(() =>
    [...trivialChanges].sort((left, right) => left.editedOffset - right.editedOffset)
  );

  const insertionCount = $derived.by(
    () => sortedGroups.flatMap((group) => group.changes || []).filter((change) => change.type === 'insertion').length
  );

  const deletionCount = $derived.by(
    () => sortedGroups.flatMap((group) => group.changes || []).filter((change) => change.type === 'deletion').length
  );

  /**
   * @param {Change} change
   * @returns {string}
   */
  function typeIcon(change) {
    if (change.type === 'deletion') return '−';
    if (change.type === 'insertion') return '+';
    return '~';
  }

  /** @param {any} group */
  function groupKind(group) {
    if (group.kind === 'replacement' || group.kind === 'adjacent_rewrite' || group.kind === 'block_rewrite') {
      return 'replacement';
    }
    return group.changes?.[0]?.type === 'deletion' ? 'deletion' : 'insertion';
  }

  /** @param {any} group */
  function groupIcon(group) {
    const kind = groupKind(group);
    if (kind === 'replacement') return '~';
    if (kind === 'deletion') return '−';
    return '+';
  }

  /** @param {any} group */
  function groupPreview(group) {
    const before = (group.descriptor?.beforeExcerpt || '').trim();
    const after = (group.descriptor?.afterExcerpt || '').trim();
    if (before && after) {
      return { pair: true, before: summarizeText(before, 26), after: summarizeText(after, 28) };
    }
    const text = after || before || group.changes?.map((/** @type {any} */ change) => change.text).join(' ') || '';
    return { pair: false, text: summarizeText(text, 60) };
  }

  /** @param {any} group */
  function isGroupAnnotated(group) {
    if (annotationTargetIds.has(group.targetId)) return true;
    return (group.changeIds || []).some((/** @type {string} */ id) => annotationChangeIds.has(id));
  }

  /**
   * @param {MouseEvent | KeyboardEvent} event
   * @param {Change} change
   */
  function handleSelect(event, change) {
    const target = event.currentTarget;
    if (!(target instanceof HTMLElement)) return;
    const rect = target.getBoundingClientRect();
    onSelectChange(change, rect.right + 8, rect.top);
  }

  /**
   * @param {MouseEvent | KeyboardEvent} event
   * @param {any} group
   */
  function handleGroupSelect(event, group) {
    const target = event.currentTarget;
    if (!(target instanceof HTMLElement)) return;
    const rect = target.getBoundingClientRect();
    onSelectGroup(group, rect.right + 8, rect.top);
    if (groups?.length) return;
    const change = group.changes?.[0] || null;
    if (change) onSelectChange(change, rect.right + 8, rect.top);
  }

  /** @param {KeyboardEvent} event */
  function handleListKeydown(event) {
    if (!railEl) return;
    const items = [...railEl.querySelectorAll('button.change-item')].filter(
      (el) => el instanceof HTMLButtonElement
    );
    if (items.length === 0) return;

    const current = document.activeElement instanceof HTMLButtonElement ? document.activeElement : null;
    const currentIndex = current ? items.indexOf(current) : -1;

    if (event.key === 'ArrowDown' || event.key === 'j') {
      event.preventDefault();
      const nextIndex = currentIndex < 0 ? 0 : (currentIndex + 1) % items.length;
      const nextEl = items[nextIndex];
      nextEl.focus();
      nextEl.scrollIntoView({ block: 'nearest' });
      selectItemElement(nextEl);
    } else if (event.key === 'ArrowUp' || event.key === 'k') {
      event.preventDefault();
      const prevIndex = currentIndex <= 0 ? items.length - 1 : currentIndex - 1;
      const prevEl = items[prevIndex];
      prevEl.focus();
      prevEl.scrollIntoView({ block: 'nearest' });
      selectItemElement(prevEl);
    } else if (event.key === 'Enter' && current && currentIndex >= 0) {
      event.preventDefault();
      selectItemElement(current);
      onJumpToEditor();
    }
  }

  /** @param {HTMLButtonElement} el */
  function selectItemElement(el) {
    const groupId = el.dataset.groupId;
    const trivialId = el.dataset.trivialId;
    const rect = el.getBoundingClientRect();
    if (groupId) {
      const group = sortedGroups.find((item) => item.id === groupId);
      if (group) {
        onSelectGroup(group, rect.right + 8, rect.top);
        if (!groups?.length && group.changes?.[0]) {
          onSelectChange(group.changes[0], rect.right + 8, rect.top);
        }
      }
      return;
    }
    if (trivialId) {
      const change = sortedTrivial.find((item) => item.id === trivialId);
      if (change) onSelectChange(change, rect.right + 8, rect.top);
    }
  }

  export function focus() {
    if (!railEl) return;
    const selectedBtn = railEl.querySelector('button.change-item.selected');
    if (selectedBtn instanceof HTMLElement) {
      selectedBtn.focus();
      selectedBtn.scrollIntoView({ block: 'nearest' });
      return;
    }
    const firstBtn = railEl.querySelector('button.change-item');
    if (firstBtn instanceof HTMLElement) {
      firstBtn.focus();
      return;
    }
    railEl.focus();
  }
</script>

<aside class="rail" aria-label="Changes" tabindex="-1" bind:this={railEl}>
  <header class="rail-head">
    <h2>Changes</h2>
    {#if sortedGroups.length > 0 || annotationCount > 0}
      <span class="tally">
        {#if sortedGroups.length > 0}
          <span class="plus">+{insertionCount}</span>
          <span class="minus">−{deletionCount}</span>
        {/if}
        {#if annotationCount > 0}
          <span class="noted-count">{sortedGroups.length > 0 ? '· ' : ''}{annotationCount} noted</span>
        {/if}
      </span>
    {/if}
  </header>

  <div class="rail-body">
    {#if sortedGroups.length === 0 && trivialCount === 0}
      <p class="empty">No edits yet. Change the draft and each edit appears here.</p>
    {:else}
      <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
      <ol class="change-list" onkeydown={handleListKeydown}>
        {#each sortedGroups as group (group.id)}
          {@const kind = groupKind(group)}
          {@const icon = groupIcon(group)}
          {@const preview = groupPreview(group)}
          {@const annotated = isGroupAnnotated(group)}
          {@const selected = (selectedTargetId && group.targetId === selectedTargetId) || group.changeIds?.includes(selectedChangeId)}
          <li>
            <button
              type="button"
              class="change-item"
              class:selected
              aria-pressed={selected}
              data-group-id={group.id}
              onclick={(event) => handleGroupSelect(event, group)}
            >
              <span
                class="type-icon"
                class:insertion={kind === 'insertion'}
                class:deletion={kind === 'deletion'}
                class:replacement={kind === 'replacement'}
                aria-hidden="true"
              >{icon}</span>
              {#if preview.pair}
                <span class="change-text pair">
                  <span class="pair-before">{preview.before}</span>
                  <span class="pair-arrow" aria-hidden="true">→</span>
                  <span class="pair-after">{preview.after}</span>
                </span>
              {:else}
                <span class="change-text" class:deleted-text={kind === 'deletion'}>{preview.text}</span>
              {/if}
              {#if annotated}<span class="noted">Noted</span>{/if}
            </button>
          </li>
        {/each}

        {#if trivialCount > 0}
          <li class="trivial-row">
            <button
              type="button"
              class="trivial-toggle"
              aria-expanded={trivialExpanded}
              onclick={() => (trivialExpanded = !trivialExpanded)}
            >
              {trivialCount} minor edit{trivialCount === 1 ? '' : 's'}
              <span class="chevron" class:open={trivialExpanded} aria-hidden="true">›</span>
            </button>
          </li>
          {#if trivialExpanded}
            {#each sortedTrivial as change (change.id)}
              {@const selected = selectedChangeId === change.id}
              <li>
                <button
                  type="button"
                  class="change-item trivial"
                  class:selected
                  aria-pressed={selected}
                  data-trivial-id={change.id}
                  onclick={(event) => handleSelect(event, change)}
                >
                  <span
                    class="type-icon"
                    class:insertion={change.type === 'insertion'}
                    class:deletion={change.type === 'deletion'}
                    aria-hidden="true"
                  >{typeIcon(change)}</span>
                  <span class="change-text" class:deleted-text={change.type === 'deletion'}>{summarizeText(change.text, 60)}</span>
                  {#if annotationChangeIds.has(change.id)}<span class="noted">Noted</span>{/if}
                </button>
              </li>
            {/each}
          {/if}
        {/if}
      </ol>
    {/if}
  </div>
</aside>

<style>
  .rail {
    display: flex;
    flex-direction: column;
    width: var(--rail-w);
    flex-shrink: 0;
    min-height: 0;
    border-right: 1px solid var(--rule);
    background: var(--sidebar-bg);
  }

  .rail:focus {
    outline: none;
  }

  .rail-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-2);
    height: 44px;
    padding: 0 var(--space-4) 0 var(--space-5);
    flex-shrink: 0;
  }

  .rail-body {
    flex: 1;
    min-height: 0;
    overflow-y: auto;
    padding: 0 var(--space-3) var(--space-8);
  }

  h2 {
    font-size: var(--text-sm);
    font-weight: 500;
    color: var(--ink-2);
  }

  .tally {
    display: flex;
    gap: 6px;
    font-size: var(--text-xs);
    color: var(--ink-3);
    font-variant-numeric: tabular-nums;
    white-space: nowrap;
  }

  .tally .plus {
    color: var(--insert-ink);
  }

  .tally .minus {
    color: var(--delete-ink);
  }

  .tally .noted-count {
    color: var(--highlight-ink);
  }

  .empty {
    padding: var(--space-2) var(--space-2) 0;
    font-size: var(--text-sm);
    color: var(--ink-3);
    text-wrap: pretty;
  }

  .change-list {
    list-style: none;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .change-item {
    position: relative;
    width: 100%;
    display: flex;
    align-items: baseline;
    gap: var(--space-2);
    min-width: 0;
    min-height: 32px;
    padding: 6px var(--space-2);
    border: none;
    border-radius: var(--radius);
    background: transparent;
    text-align: left;
    cursor: pointer;
    transition:
      background-color var(--transition-fast),
      box-shadow var(--transition-fast);
  }

  .change-item:hover {
    background: var(--hover);
  }

  .change-item:active {
    background: var(--press);
  }

  .change-item.selected {
    background: var(--selected-bg);
    box-shadow: inset 0 0 0 1px var(--selected-ring);
  }

  .change-item.selected:hover {
    background: var(--selected-bg);
  }

  .change-item:focus-visible,
  .trivial-toggle:focus-visible {
    outline-offset: -2px;
  }

  .type-icon {
    flex-shrink: 0;
    width: 11px;
    font-size: var(--text-sm);
    font-weight: 600;
    text-align: center;
    color: var(--ink-3);
  }

  .type-icon.insertion {
    color: var(--insert-ink);
  }

  .type-icon.deletion {
    color: var(--delete-ink);
  }

  .type-icon.replacement {
    color: var(--insert-ink);
  }

  .change-text {
    flex: 1;
    min-width: 0;
    font-size: var(--text-sm);
    color: var(--ink);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .change-text.deleted-text {
    color: var(--ink-2);
    text-decoration: line-through;
    text-decoration-color: var(--delete-line);
  }

  .change-text.pair {
    display: flex;
    align-items: baseline;
    gap: 4px;
  }

  .pair-before {
    color: var(--delete-ink);
    text-decoration: line-through;
    text-decoration-color: var(--delete-line);
    overflow: hidden;
    text-overflow: ellipsis;
    flex-shrink: 1;
  }

  .pair-arrow {
    color: var(--ink-3);
    flex-shrink: 0;
    font-size: 11px;
  }

  .pair-after {
    color: var(--insert-ink);
    overflow: hidden;
    text-overflow: ellipsis;
    flex-shrink: 1;
  }

  .change-item.trivial .change-text {
    color: var(--ink-2);
  }

  .noted {
    flex-shrink: 0;
    font-size: 11px;
    font-weight: 500;
    color: var(--highlight-ink);
  }

  .trivial-row {
    margin-top: var(--space-3);
  }

  .trivial-toggle {
    display: inline-flex;
    align-items: center;
    gap: var(--space-1);
    height: 28px;
    padding: 0 var(--space-2);
    border: none;
    border-radius: var(--radius-sm);
    background: transparent;
    font-size: var(--text-xs);
    color: var(--ink-3);
    cursor: pointer;
    transition:
      background-color var(--transition-fast),
      color var(--transition-fast),
      transform 140ms var(--ease);
  }

  .trivial-toggle:hover {
    color: var(--ink);
    background: var(--hover);
  }

  .trivial-toggle:active {
    background: var(--press);
    transform: scale(0.97);
  }

  .chevron {
    display: inline-block;
    transition: transform var(--transition-fast);
  }

  .chevron.open {
    transform: rotate(90deg);
  }
</style>
