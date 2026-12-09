<script>
  import { SHORTCUT_GROUPS } from '$lib/review/keymap.js';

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

    <div class="groups">
      {#each SHORTCUT_GROUPS as group (group.id)}
        <section class="group" aria-labelledby={`shortcut-group-${group.id}`}>
          <h3 id={`shortcut-group-${group.id}`}>{group.title}</h3>
          <dl>
            {#each group.items as shortcut (shortcut.id)}
              <div class="row">
                <dt>{shortcut.help}</dt>
                <dd><kbd>{shortcut.keys}</kbd></dd>
              </div>
            {/each}
          </dl>
        </section>
      {/each}
    </div>

    <p class="note">Click an edit to jump there. ⌥-click an insertion to select without moving the cursor.</p>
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
    width: min(560px, calc(100vw - 48px));
    padding: var(--space-5) var(--space-6) var(--space-6);
    border-radius: var(--radius-lg);
    background: var(--sheet-bg);
    -webkit-backdrop-filter: blur(28px) saturate(1.5);
    backdrop-filter: blur(28px) saturate(1.5);
    box-shadow:
      inset 0 1px 0 var(--glass-specular),
      var(--shadow-pop);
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
    margin: 0 calc(-1 * var(--space-2)) var(--space-4) 0;
  }

  h2 {
    font-size: var(--text-md);
    font-weight: 600;
    text-wrap: balance;
  }

  .groups {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: var(--space-5) var(--space-6);
  }

  .group h3 {
    font-size: 11px;
    font-weight: 600;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    color: var(--ink-3);
    margin-bottom: var(--space-2);
  }

  dl {
    display: flex;
    flex-direction: column;
    gap: 7px;
  }

  .row {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: var(--space-3);
    font-size: var(--text-sm);
  }

  dt {
    color: var(--ink-2);
  }

  dd {
    flex-shrink: 0;
  }

  dd kbd {
    font-size: var(--text-xs);
    font-weight: 500;
    color: var(--ink);
    white-space: nowrap;
  }

  .note {
    margin-top: var(--space-5);
    padding-top: var(--space-3);
    border-top: 1px solid var(--rule);
    font-size: var(--text-xs);
    color: var(--ink-3);
    text-wrap: pretty;
  }

  @media (max-width: 540px) {
    .groups {
      grid-template-columns: 1fr;
    }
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
