#!/usr/bin/env node

import assert from 'node:assert/strict';
import { computeDiff } from '../src/lib/utils/diff.js';
import {
  createAnnotationRecord,
  isVisibleChange,
  reanchorAnnotation,
  resolveAnnotations,
} from '../src/lib/utils/annotations.js';
import {
  createChangeGroups,
  createReviewTargetFromGroup,
  resolveReviewTargets,
} from '../src/lib/utils/review-targets.js';

function testExactAnnotationResolution() {
  const original = 'alpha\nbeta\ngamma';
  const edited = 'alpha\nbeta refined\ngamma';
  const diff = computeDiff(original, edited, []);
  const change = diff.changes.find((entry) => entry.type === 'insertion' && entry.text.includes('refined'));
  assert.ok(change, 'expected insertion change');

  const annotation = createAnnotationRecord({
    change,
    editedText: edited,
    rationale: 'Name the refinement explicitly.',
  });

  const resolved = resolveAnnotations([annotation], diff, edited);
  assert.equal(resolved[0]?.status, 'active', 'expected exact annotation to stay active');
  assert.equal(resolved[0]?.resolvedChangeId, change.id, 'expected exact annotation to preserve change id');
}

function testAnnotationReattachesAfterOffsetShift() {
  const original = 'alpha\nbeta\ngamma';
  const firstEdit = 'alpha\nbeta refined\ngamma';
  const secondEdit = 'intro\nalpha\nbeta refined\ngamma';

  const firstDiff = computeDiff(original, firstEdit, []);
  const annotatedChange = firstDiff.changes.find(
    (entry) => entry.type === 'insertion' && entry.text.includes('refined')
  );
  assert.ok(annotatedChange, 'expected annotated change in first diff');

  const annotation = createAnnotationRecord({
    change: annotatedChange,
    editedText: firstEdit,
    rationale: 'Keep the stronger wording.',
  });

  const secondDiff = computeDiff(original, secondEdit, firstDiff.changes, firstDiff._editedText);
  const resolved = resolveAnnotations([annotation], secondDiff, secondEdit);

  assert.equal(resolved[0]?.status, 'active', 'expected annotation to reattach after offset shift');
  assert.ok(resolved[0]?.resolvedChangeId, 'expected a resolved change id after offset shift');
}

function testAmbiguousDuplicateChangeBecomesStale() {
  const original = 'alpha\nbridge\nalpha';
  const edited = 'alpha revised\nbridge\nalpha revised';
  const diff = computeDiff(original, edited, []);
  const visibleChanges = diff.changes.filter(isVisibleChange);
  const topChange = visibleChanges.find(
    (entry) => entry.type === 'insertion' && entry.location.line === 1 && entry.text.includes('revised')
  );
  assert.ok(topChange, 'expected top change to annotate');

  const annotation = createAnnotationRecord({
    change: topChange,
    editedText: edited,
    rationale: 'Clarify the alpha line.',
  });

  const drifted = {
    ...annotation,
    target: {
      ...annotation.target,
      changeId: null,
      blockKey: '',
      beforeLine: '',
      lineText: 'alpha revised',
      afterLine: '',
    },
  };

  const resolved = resolveAnnotations([drifted], diff, edited);
  assert.equal(resolved[0]?.status, 'stale', 'expected ambiguous duplicate change to go stale');
}

function testWhitespaceOnlyChangeDoesNotCreateActiveTarget() {
  const original = 'alpha';
  const edited = 'alpha ';
  const diff = computeDiff(original, edited, []);
  assert.equal(diff.changes.filter(isVisibleChange).length, 0, 'expected whitespace-only diff to be invisible');
}

function testReanchorClearsStaleTargetId() {
  const original = 'alpha\nbeta\ngamma';
  const firstEdit = 'alpha\nbeta revised\ngamma';
  const secondEdit = 'alpha\nbeta\ngamma expanded';

  const firstDiff = computeDiff(original, firstEdit, []);
  const firstGroups = createChangeGroups(firstDiff.changes, firstEdit);
  const firstTarget = createReviewTargetFromGroup(firstGroups[0], {
    editedText: firstEdit,
    documentEpoch: 1,
  });
  const note = createAnnotationRecord({
    change: firstGroups[0].changes[0],
    editedText: firstEdit,
    rationale: 'Tighten phrasing.',
    reviewTarget: firstTarget,
  });

  const secondDiff = computeDiff(original, secondEdit, firstDiff.changes, firstDiff._editedText);
  const secondGroups = createChangeGroups(secondDiff.changes, secondEdit);
  const staleTargets = resolveReviewTargets([firstTarget], { ...secondDiff, groups: secondGroups }, secondEdit);
  assert.equal(staleTargets[0]?.status, 'stale', 'original target should go stale after rewrite');

  const newChange = secondDiff.changes.find((entry) => entry.text.includes('expanded'));
  assert.ok(newChange, 'expected new change in second diff');

  // Reanchoring without a replacement review target must clear the stale targetId
  // so resolution does not stay pinned to the dead target.
  const reanchoredWithoutTarget = reanchorAnnotation(note, newChange, secondEdit, null);
  assert.equal(reanchoredWithoutTarget.targetId, null, 'reanchor without target should clear stale targetId');
  const resolvedWithoutTarget = resolveAnnotations([reanchoredWithoutTarget], secondDiff, secondEdit, staleTargets);
  assert.equal(resolvedWithoutTarget[0]?.status, 'active', 'reanchored note should resolve active');
  assert.equal(resolvedWithoutTarget[0]?.resolvedChangeId, newChange.id);

  // Reanchoring onto a new active review target binds to the new target cleanly.
  const newTarget = createReviewTargetFromGroup(secondGroups[0], {
    editedText: secondEdit,
    documentEpoch: 2,
  });
  const activeTargets = resolveReviewTargets(
    [firstTarget, newTarget],
    { ...secondDiff, groups: secondGroups },
    secondEdit
  );
  const reanchoredWithTarget = reanchorAnnotation(note, newChange, secondEdit, newTarget);
  const resolvedWithTarget = resolveAnnotations([reanchoredWithTarget], secondDiff, secondEdit, activeTargets);
  assert.equal(resolvedWithTarget[0]?.status, 'active');
  assert.equal(resolvedWithTarget[0]?.annotation.targetId, newTarget.id);
}

function main() {
  testExactAnnotationResolution();
  testAnnotationReattachesAfterOffsetShift();
  testAmbiguousDuplicateChangeBecomesStale();
  testWhitespaceOnlyChangeDoesNotCreateActiveTarget();
  testReanchorClearsStaleTargetId();
  console.log('annotations: all checks passed');
}

try {
  main();
} catch (error) {
  console.error(error);
  process.exitCode = 1;
}
