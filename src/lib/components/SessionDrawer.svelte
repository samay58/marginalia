<script>
  /** @type {{ open?: boolean, generalNotes?: string, onNotesInput?: (event: Event & { currentTarget: HTMLTextAreaElement }) => void, onClose?: () => void }} */
  let {
    open = false,
    generalNotes = '',
    onNotesInput = () => {},
    onClose = () => {},
  } = $props();

  /** @type {HTMLTextAreaElement | null} */
  let textarea = $state(null);

  $effect(() => {
    if (!open || typeof document === 'undefined') return;
    const previousFocus = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    queueMicrotask(() => textarea?.focus());
    return () => {
      if (previousFocus && previousFocus.isConnected) {
        previousFocus.focus();
      }
    };
  });
</script>

{#if open}
  <section class="session-notes" aria-labelledby="session-notes-title">
    <header>
      <div class="heading">
        <h2 id="session-notes-title">Session notes</h2>
        <p>Guidance for the whole draft. The agent reads this before your edits.</p>
      </div>
      <button type="button" class="btn icon-btn" aria-label="Close session notes" title="Close (Esc)" onclick={onClose}>
        <svg width="12" height="12" viewBox="0 0 12 12" aria-hidden="true"><path d="M2.5 2.5l7 7m0-7l-7 7" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" /></svg>
      </button>
    </header>
    <textarea
      bind:this={textarea}
      class="field"
      aria-labelledby="session-notes-title"
      value={generalNotes}
      oninput={onNotesInput}
      placeholder="Shorter overall. Lead with the ask."
    ></textarea>
  </section>
{/if}

<style>
  .session-notes {
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    height: clamp(8.5rem, 24vh, 13.5rem);
    min-height: 0;
    padding: var(--space-3) var(--space-5) var(--space-4);
    border-top: 1px solid var(--rule);
    background: var(--chrome-bg);
    flex-shrink: 0;
  }

  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-3);
    margin-right: calc(-1 * var(--space-2));
  }

  .heading {
    display: flex;
    align-items: baseline;
    gap: var(--space-3);
    min-width: 0;
  }

  h2 {
    font-size: var(--text-sm);
    font-weight: 500;
    color: var(--ink-2);
    white-space: nowrap;
  }

  p {
    font-size: var(--text-xs);
    color: var(--ink-3);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  textarea {
    flex: 1;
    min-height: 0;
  }
</style>
