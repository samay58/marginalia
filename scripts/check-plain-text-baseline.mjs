#!/usr/bin/env node

import assert from 'node:assert/strict';
import { get } from 'svelte/store';
import { markdownToPlainText } from '../src/lib/utils/markdown-plain-text.js';
import {
  diffResult,
  editedContent,
  editedPlainText,
  flushPlainTextDebounce,
  initializeWithContent,
  originalContent,
  originalPlainText,
  restoreFromSnapshot,
  updatePlainText,
} from '../src/lib/stores/review-session.js';

const originalMarkdown = `<!-- REVIEW -->
# Marginalia Self Test

This maybe explains the plan but does not say the point directly.

Read the [guide](https://example.com/v1).

- Ship the draft
`;

const editedMarkdown = `<!-- REVIEW -->

# Marginalia Self Test

This maybe, could potentially be what the plan is about the plan but does not say

The point is made but is stale.
`;

function testMarkdownProjection() {
  assert.equal(
    markdownToPlainText(originalMarkdown),
    [
      'Marginalia Self Test',
      'This maybe explains the plan but does not say the point directly.',
      'Read the guide.',
      'Ship the draft',
    ].join('\n')
  );

  const tableMarkdown = `| When | Use |\n| --- | --- |\n| Draft | Marginalia |\n`;
  assert.equal(
    markdownToPlainText(tableMarkdown),
    ['When Use', 'Draft Marginalia'].join('\n'),
    'GFM table separator rows must be excluded from plain-text baseline'
  );
}

function testFreshLoadSeedsCleanBaseline() {
  initializeWithContent('/tmp/marginalia-self-test-draft.md', originalMarkdown);
  assert.equal(get(originalContent), originalMarkdown);
  assert.equal(get(editedContent), originalMarkdown);
  assert.equal(get(originalPlainText), markdownToPlainText(originalMarkdown));
  assert.equal(get(editedPlainText), markdownToPlainText(originalMarkdown));
}

function testRecoveryDoesNotTrustContaminatedOriginalPlainText() {
  restoreFromSnapshot({
    filePath: '/tmp/marginalia-self-test-draft.md',
    originalContent: originalMarkdown,
    editedContent: editedMarkdown,
    originalPlainText:
      'Marginalia Self Test\nThis maybe what the plan is about the plan but does not say the point directly.\nThe draft is good.',
    editedPlainText: markdownToPlainText(editedMarkdown),
  });

  assert.equal(get(originalContent), originalMarkdown);
  assert.equal(get(editedContent), editedMarkdown);
  assert.equal(
    get(originalPlainText),
    markdownToPlainText(originalMarkdown),
    'recovered original plain text must be derived from original markdown, not stale snapshot text'
  );
  assert.ok(!get(originalPlainText).includes('what the plan is about'));
}

function testTypingDebounceDoesNotSyncDiffUntilFlushed() {
  initializeWithContent('/tmp/debounce-draft.md', originalMarkdown);
  let diffUpdates = 0;
  const unsubscribe = diffResult.subscribe(() => {
    diffUpdates += 1;
  });
  const initialCount = diffUpdates;

  const updated = markdownToPlainText(originalMarkdown) + '\nNew closing sentence.';
  updatePlainText(updated);

  assert.equal(
    diffUpdates,
    initialCount,
    'updatePlainText must not synchronously recompute diffResult before the debounce fires'
  );

  flushPlainTextDebounce();
  assert.equal(
    diffUpdates,
    initialCount + 1,
    'flushPlainTextDebounce must synchronously update diffResult for finalization'
  );
  assert.equal(get(diffResult)?._editedText, updated);
  unsubscribe();
}

async function testInitializeCancelsPendingDebounceFromPriorDocument() {
  initializeWithContent('/tmp/doc-one-draft.md', originalMarkdown);
  updatePlainText('stale text from document one');

  const secondDoc = '# Second Doc\n\nFresh content.';
  initializeWithContent('/tmp/doc-two-draft.md', secondDoc);

  await new Promise((resolve) => setTimeout(resolve, 180));

  assert.equal(
    get(diffResult)?._editedText,
    markdownToPlainText(secondDoc),
    'pending debounce timer from previous document must not overwrite the new document'
  );
}

async function main() {
  testMarkdownProjection();
  testFreshLoadSeedsCleanBaseline();
  testRecoveryDoesNotTrustContaminatedOriginalPlainText();
  testTypingDebounceDoesNotSyncDiffUntilFlushed();
  await testInitializeCancelsPendingDebounceFromPriorDocument();
  console.log('plain-text-baseline: all checks passed');
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
