<script>
  import { SHORTCUTS } from '$lib/review/keymap.js';

  /** @type {{ open: boolean, onClose: () => void }} */
  let { open, onClose } = $props();

  /** @type {HTMLDivElement | null} */
  let sheet = $state(null);

  $effect(() => {
    if (!open || typeof document === 'undefined') return;
    const previousFocus = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    queueMicrotask(() => sheet?.focus());
    return () => {
      if (previousFocus && previousFocus.isConnected) {
        previousFocus.focus();
      }
    };
  });

  /** @param {KeyboardEvent} event */
  function handleKeydown(event) {
    if (event.key !== 'Tab' || !sheet) return;
    const focusables = [...sheet.querySelectorAll('button, [href], input, textarea, [tabindex]:not([tabindex="-1"])')]
      .filter((el) => el instanceof HTMLElement && !el.hasAttribute('disabled'));
    if (focusables.length === 0) {
      event.preventDefault();
      return;
    }
    const first = /** @type {HTMLElement} */ (focusables[0]);
    const last = /** @type {HTMLElement} */ (focusables[focusables.length - 1]);
    if (event.shiftKey && (document.activeElement === first || document.activeElement === sheet)) {
      event.preventDefault();
      last.focus();
    } else if (!event.shiftKey && document.activeElement === last) {
      event.preventDefault();
      first.focus();
    }
  }
</script>

{#if open}
  <div class="scrim" role="presentation" onclick={onClose}></div>
  <div
    class="sheet"
    role="dialog"
    aria-modal="true"
    aria-labelledby="help-title"
    tabindex="-1"
    bind:this={sheet}
    onkeydown={handleKeydown}
  >
    <header>
      <h2 id="help-title">Keyboard shortcuts</h2>
      <button type="button" class="btn icon-btn" aria-label="Close" onclick={onClose}>
        <svg width="12" height="12" viewBox="0 0 12 12" aria-hidden="true"><path d="M2.5 2.5l7 7m0-7l-7 7" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" /></svg>
      </button>
    </header>
    <dl>
      {#each SHORTCUTS as shortcut}
        <div class="row">
          <dt>{shortcut.help}</dt>
          <dd><kbd>{shortcut.keys}</kbd></dd>
        </div>
      {/each}
    </dl>
    <p class="note">Click any edit to select it. ⌥-click an insertion to select without moving the cursor.</p>
  </div>
{/if}

<style>
  .scrim {
    position: fixed;
    inset: 0;
    background: var(--scrim);
    z-index: var(--z-modal);
    animation: fade var(--dur-fast) var(--ease);
  }

  .sheet {
    position: fixed;
    top: 50%;
    left: 50%;
    transform: translate(-50%, -50%);
    width: min(440px, calc(100vw - 48px));
    padding: var(--space-5) var(--space-6) var(--space-6);
    border-radius: 12px;
    background: var(--surface);
    box-shadow: var(--shadow-pop);
    z-index: calc(var(--z-modal) + 1);
    animation: sheet-in var(--dur) var(--ease);
  }

  .sheet:focus {
    outline: none;
  }

  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    margin: 0 calc(-1 * var(--space-2)) var(--space-3) 0;
  }

  h2 {
    font-size: var(--text-md);
    font-weight: 600;
    text-wrap: balance;
  }

  dl {
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .row {
    display: flex;
    justify-content: space-between;
    gap: var(--space-4);
    font-size: var(--text-sm);
  }

  dt {
    color: var(--ink-2);
  }

  dd kbd {
    font-size: var(--text-sm);
    color: var(--ink);
  }

  .note {
    margin-top: var(--space-5);
    font-size: var(--text-xs);
    color: var(--ink-3);
  }

  @keyframes fade {
    from {
      opacity: 0;
    }
  }

  @keyframes sheet-in {
    from {
      opacity: 0;
      transform: translate(-50%, -50%) scale(0.97);
    }
  }
</style>
