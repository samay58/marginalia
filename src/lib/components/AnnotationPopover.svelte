<script>
  import AnnotationEditor from './AnnotationEditor.svelte';

  /** @type {{ changeId?: string, text?: string, draft?: string, x?: number, y?: number, visible?: boolean, canRemove?: boolean, onDraftInput?: (value: string) => void, onSave?: (data: {changeId: string, rationale: string}) => void, onRemove?: (data: {changeId: string}) => void, onClose?: () => void }} */
  let {
    changeId = '',
    text = '',
    draft = '',
    x = 0,
    y = 0,
    visible = false,
    canRemove = false,
    onDraftInput = () => {},
    onSave = () => {},
    onRemove = () => {},
    onClose = () => {},
  } = $props();

  const EDGE_MARGIN = 16;
  const TOP_SAFE = 60;
  const BOTTOM_SAFE = 48;
  const DEFAULT_WIDTH = 320;
  const DEFAULT_HEIGHT = 260;

  /** @type {HTMLDivElement | null} */
  let popoverEl = $state(null);
  let viewportW = $state(typeof window === 'undefined' ? 1280 : window.innerWidth);
  let viewportH = $state(typeof window === 'undefined' ? 900 : window.innerHeight);
  let measuredHeight = $state(DEFAULT_HEIGHT);

  $effect(() => {
    if (!visible || typeof window === 'undefined') return;
    const syncViewport = () => {
      viewportW = window.innerWidth;
      viewportH = window.innerHeight;
    };
    syncViewport();
    window.addEventListener('resize', syncViewport);
    return () => window.removeEventListener('resize', syncViewport);
  });

  $effect(() => {
    if (!visible || !popoverEl) return;
    text;
    canRemove;
    const rect = popoverEl.getBoundingClientRect();
    if (rect.height > 0) {
      measuredHeight = Math.ceil(rect.height);
    }
  });

  const placement = $derived.by(() => {
    const maxLeft = Math.max(EDGE_MARGIN, viewportW - DEFAULT_WIDTH - EDGE_MARGIN);
    const clampedLeft = Math.max(EDGE_MARGIN, Math.min(x, maxLeft));
    const flippedX = x > maxLeft;

    const maxBottom = viewportH - BOTTOM_SAFE;
    const fitsBelow = y + measuredHeight <= maxBottom;
    const rawTop = fitsBelow ? y : y - measuredHeight - 8;
    const clampedTop = Math.max(TOP_SAFE, Math.min(rawTop, Math.max(TOP_SAFE, maxBottom - measuredHeight)));

    return {
      left: Math.round(clampedLeft),
      top: Math.round(clampedTop),
      origin: `${flippedX ? 'right' : 'left'} ${fitsBelow ? 'top' : 'bottom'}`,
    };
  });

  $effect(() => {
    if (!visible || typeof document === 'undefined') return;
    const previousFocus = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    return () => {
      if (previousFocus && previousFocus.isConnected) {
        previousFocus.focus();
      }
    };
  });

  /** @param {KeyboardEvent} event */
  function handlePopoverKeydown(event) {
    if (event.key !== 'Tab' || !popoverEl) return;
    const focusables = [...popoverEl.querySelectorAll('button, textarea, input, [tabindex]:not([tabindex="-1"])')]
      .filter((el) => el instanceof HTMLElement && !el.hasAttribute('disabled'));
    if (focusables.length === 0) return;
    const first = /** @type {HTMLElement} */ (focusables[0]);
    const last = /** @type {HTMLElement} */ (focusables[focusables.length - 1]);
    if (event.shiftKey && document.activeElement === first) {
      event.preventDefault();
      last.focus();
    } else if (!event.shiftKey && document.activeElement === last) {
      event.preventDefault();
      first.focus();
    }
  }

  function handleSave() {
    const rationale = draft.trim();
    if (!changeId || !rationale) return;
    onSave({ changeId, rationale });
  }

  function handleRemove() {
    if (!changeId) return;
    onRemove({ changeId });
  }
</script>

{#if visible}
  <div class="popover-backdrop" role="presentation" onclick={onClose}></div>

  <div
    bind:this={popoverEl}
    class="popover"
    style="left: {placement.left}px; top: {placement.top}px; transform-origin: {placement.origin};"
    role="dialog"
    aria-modal="true"
    aria-label="Rationale"
    tabindex="-1"
    onkeydown={handlePopoverKeydown}
  >
    <AnnotationEditor
      excerpt={text}
      value={draft}
      autofocus={visible}
      canRemove={canRemove}
      saveLabel={canRemove ? 'Update' : 'Save'}
      onInput={onDraftInput}
      onSave={handleSave}
      onCancel={onClose}
      onRemove={handleRemove}
    />
  </div>
{/if}

<style>
  .popover-backdrop {
    position: fixed;
    inset: 0;
    z-index: var(--z-popover);
  }

  .popover {
    position: fixed;
    width: 320px;
    padding: var(--space-4);
    border-radius: var(--radius-lg);
    background: var(--sheet-bg);
    -webkit-backdrop-filter: blur(26px) saturate(1.5);
    backdrop-filter: blur(26px) saturate(1.5);
    box-shadow:
      inset 0 1px 0 var(--glass-specular),
      var(--shadow-pop);
    z-index: calc(var(--z-popover) + 1);
    animation: pop-in var(--dur-fast) var(--ease);
  }

  @keyframes pop-in {
    from {
      opacity: 0;
      transform: scale(0.96);
    }
  }
</style>
