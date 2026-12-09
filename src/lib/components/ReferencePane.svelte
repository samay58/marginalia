<script>
  /** @type {{ referenceFiles?: Array<{ path: string, name: string, content: string }>, activeReferenceIndex?: number, onSelectIndex?: (index: number) => void, onPickReferenceFile?: () => void, onClose?: () => void }} */
  let {
    referenceFiles = [],
    activeReferenceIndex = 0,
    onSelectIndex = () => {},
    onPickReferenceFile = () => {},
    onClose = () => {},
  } = $props();
</script>

<aside class="reference-pane" aria-label="References">
  <header>
    <h2>References</h2>
    <div class="header-actions">
      <button type="button" class="btn" onclick={onPickReferenceFile} title="Add a reference file">Add file</button>
      <button type="button" class="btn icon-btn" aria-label="Close references" title="Close (Esc)" onclick={onClose}>
        <svg width="12" height="12" viewBox="0 0 12 12" aria-hidden="true"><path d="M2.5 2.5l7 7m0-7l-7 7" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" /></svg>
      </button>
    </div>
  </header>

  {#if referenceFiles.length === 0}
    <p class="empty">Keep up to three files beside the draft while you review.</p>
  {:else}
    <div class="tabs" role="tablist">
      {#each referenceFiles as ref, index (ref.path)}
        <button
          type="button"
          role="tab"
          aria-selected={index === activeReferenceIndex}
          class="tab"
          class:active={index === activeReferenceIndex}
          onclick={() => onSelectIndex(index)}
          title={ref.path}
        >
          {ref.name}
        </button>
      {/each}
    </div>

    <pre class="content">{referenceFiles[activeReferenceIndex]?.content}</pre>
  {/if}
</aside>

<style>
  .reference-pane {
    display: flex;
    flex-direction: column;
    height: 100%;
    min-height: 0;
  }

  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    height: 44px;
    padding: 0 var(--space-2) 0 var(--space-5);
    flex-shrink: 0;
  }

  .header-actions {
    display: flex;
    align-items: center;
    gap: 2px;
  }

  h2 {
    font-size: var(--text-sm);
    font-weight: 500;
    color: var(--ink-2);
  }

  .empty {
    padding: var(--space-2) var(--space-5);
    font-size: var(--text-sm);
    color: var(--ink-3);
  }

  .tabs {
    display: flex;
    gap: 2px;
    padding: 0 var(--space-3) var(--space-2);
    overflow-x: auto;
    flex-shrink: 0;
  }

  .tab {
    height: 28px;
    padding: 0 var(--space-2);
    border: none;
    border-radius: var(--radius-sm);
    background: transparent;
    font-size: var(--text-xs);
    color: var(--ink-2);
    white-space: nowrap;
    cursor: pointer;
    transition:
      background-color var(--transition-fast),
      color var(--transition-fast),
      transform 140ms var(--ease);
  }

  .tab:hover {
    background: var(--hover);
    color: var(--ink);
  }

  .tab:active {
    background: var(--press);
    transform: scale(0.97);
  }

  .tab.active {
    background: var(--press);
    color: var(--ink);
  }

  .content {
    flex: 1;
    min-height: 0;
    overflow: auto;
    margin: 0;
    padding: var(--space-3) var(--space-5) var(--space-8);
    border-top: 1px solid var(--rule);
    font-family: var(--font-sans);
    font-size: var(--text-sm);
    line-height: 1.6;
    color: var(--ink);
    white-space: pre-wrap;
    overflow-wrap: anywhere;
  }
</style>
