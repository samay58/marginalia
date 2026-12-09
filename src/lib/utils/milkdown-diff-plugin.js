import { $prose } from '@milkdown/utils';
import { Plugin, PluginKey } from '@milkdown/prose/state';
import { Decoration, DecorationSet } from '@milkdown/prose/view';
import { editorViewCtx } from '@milkdown/core';
import { buildTextMap } from './prosemirror-text.js';
import { getDecorationUpdateDecision } from './diff-render-state.js';

const diffPluginKey = new PluginKey('marginalia-diff');

/**
 * @typedef {import('./diff.js').Change} Change
 * @typedef {import('./diff.js').DiffResult} DiffResult
 * @typedef {{ text: string, offsets: number[] }} TextMap
 * @typedef {(changeId: string, text: string, x: number, y: number, meta?: { changeType: 'deletion' | 'insertion', altKey: boolean }) => void} ChangeClickHandler
 */

/**
 * Create a deletion widget that stays visually present in the manuscript without
 * becoming part of the editable text flow.
 * @param {Change} change
 * @param {boolean} selected
 * @param {boolean} annotated
 */
function createDeletionWidget(change, selected = false, annotated = false) {
  const span = document.createElement('span');
  const classes = ['struck'];
  if (annotated) classes.push('annotated');
  if (selected) classes.push('selected');
  span.className = classes.join(' ');
  span.setAttribute('contenteditable', 'false');
  span.dataset.changeId = change.id;
  span.dataset.changeText = change.text;
  span.dataset.changeType = 'deletion';
  span.textContent = change.text;
  return span;
}

/**
 * Create decorations from diff result
 * Verifies current doc text matches the diffed text to prevent misaligned ranges.
 */
/**
 * @param {import('@milkdown/prose/model').Node} doc
 * @param {TextMap} textMap
 * @param {DiffResult | null} diffResult
 * @param {string | null} selectedChangeId
 * @param {Set<string>} annotatedChangeIds
 */
function createDiffDecorations(doc, textMap, diffResult, selectedChangeId, annotatedChangeIds) {
  if (!diffResult || !diffResult.changes || diffResult.changes.length === 0) {
    return DecorationSet.empty;
  }

  const offsets = textMap.offsets;
  /** @param {number} offset */
  const offsetToPos = (offset) => {
    // Return null for any invalid offset - widget will be skipped
    if (!offsets || offsets.length === 0) return null;
    if (offset < 0) return null;
    // offsets now has a sentinel at the end, so length is text.length + 1
    if (offset >= offsets.length) return null;
    return offsets[offset];
  };

  const decorations = [];

  for (const change of diffResult.changes) {
    // Skip whitespace-only changes to reduce noise
    if (!change.text || change.text.trim().length === 0) {
      continue;
    }

    const docPos = offsetToPos(change.editedOffset);
    if (docPos === null) {
      continue;
    }

    const isSelected = selectedChangeId === change.id;
    const isAnnotated = annotatedChangeIds?.has(change.id) || false;

    if (change.type === 'deletion') {
      decorations.push(
        Decoration.widget(docPos, () => createDeletionWidget(change, isSelected, isAnnotated), {
          side: -1,
          key: change.id,
          ignoreSelection: true,
        })
      );
    } else if (change.type === 'insertion') {
      // Inline decoration - highlights the inserted text
      // Use an exclusive end offset so we highlight the full insertion.
      // offsets[endOffset] maps to the position *after* the last inserted char.
      const endOffset = change.editedOffset + change.text.length;
      let endPos = offsetToPos(endOffset);

      if (endOffset > 0) {
        const lastCharPos = offsetToPos(endOffset - 1);
        if (lastCharPos !== null) {
          const minEndPos = lastCharPos + 1;
          if (endPos === null || endPos < minEndPos) {
            endPos = minEndPos;
          }
        }
      }

      if (endPos !== null && endPos > docPos) {
        const classes = ['added'];
        if (isAnnotated) classes.push('annotated');
        if (isSelected) classes.push('selected');
        decorations.push(
          Decoration.inline(docPos, endPos, {
            class: classes.join(' '),
            'data-change-id': change.id,
            'data-change-text': change.text,
            'data-change-type': 'insertion',
          })
        );
      }
    }
  }

  return DecorationSet.create(doc, decorations);
}

/**
 * Create the diff decoration plugin
 * @param {() => DiffResult | null} getDiffResult
 * @param {ChangeClickHandler} onClickChange
 * @param {() => string | null} [getSelectedChangeId]
 * @param {() => Set<string>} [getAnnotatedChangeIds]
 */
export function createDiffPlugin(
  getDiffResult,
  onClickChange,
  getSelectedChangeId = () => null,
  getAnnotatedChangeIds = () => new Set()
) {
  return $prose(() => {
    return new Plugin({
      key: diffPluginKey,

      state: {
        init() {
          return DecorationSet.empty;
        },

        apply(tr, oldDecorations, oldState, newState) {
          // Explicit trigger: full rebuild from latest diff data
          if (tr.getMeta(diffPluginKey) === 'update') {
            const diffResult = getDiffResult();
            const textMap = buildTextMap(newState.doc);
            const decision = getDecorationUpdateDecision({
              diffSnapshot: diffResult,
              currentText: textMap.text,
              hasStableDecorations: oldDecorations !== DecorationSet.empty,
            });
            if (decision.action === 'preserve') {
              return oldDecorations.map(tr.mapping, tr.doc);
            }
            if (decision.action === 'clear') {
              return DecorationSet.empty;
            }
            return createDiffDecorations(
              newState.doc,
              textMap,
              diffResult,
              getSelectedChangeId(),
              getAnnotatedChangeIds()
            );
          }
          // Normal keystroke: cheaply map existing decoration positions
          if (tr.docChanged) {
            return oldDecorations.map(tr.mapping, tr.doc);
          }
          return oldDecorations;
        },
      },

      props: {
        decorations(state) {
          return this.getState(state);
        },

        handleClick(view, pos, event) {
          const target = event.target;
          const targetElement =
            target instanceof HTMLElement
              ? target
              : target instanceof Text
                ? target.parentElement
                : null;
          if (!targetElement || !onClickChange) {
            return false;
          }

          const changeEl = targetElement.closest('[data-change-id]');
          if (!(changeEl instanceof HTMLElement)) {
            return false;
          }
          const changeId = changeEl.dataset?.changeId;
          const changeText = changeEl.dataset?.changeText;
          const changeType = changeEl.dataset?.changeType;

          // Deletions are read-only widgets and always intercept clicks.
          // Bare clicks on insertions select the edit and let ProseMirror place
          // the caret so text stays editable; Alt-click selects without moving the caret.
          if (changeType !== 'deletion' && changeType !== 'insertion') {
            return false;
          }

          if (changeId && changeText) {
            const rect = changeEl.getBoundingClientRect();
            onClickChange(changeId, changeText, rect.right + 8, rect.top, {
              changeType,
              altKey: event.altKey,
            });
            return changeType === 'deletion' || event.altKey;
          }
          return false;
        },
      },
    });
  });
}

/**
 * Trigger a diff update
 */
/**
 * @param {import('@milkdown/core').Editor} editor
 */
export function triggerDiffUpdate(editor) {
  try {
    const view = editor.ctx.get(editorViewCtx);
    if (view) {
      const tr = view.state.tr.setMeta(diffPluginKey, 'update');
      view.dispatch(tr);
    }
  } catch (e) {
    console.error('Failed to trigger diff update:', e);
  }
}

export default { createDiffPlugin, triggerDiffUpdate, diffPluginKey };
