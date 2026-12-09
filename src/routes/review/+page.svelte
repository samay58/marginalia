<script>
  import { onMount } from 'svelte';
  import { invoke } from '@tauri-apps/api/core';
  import { getCurrentWindow } from '@tauri-apps/api/window';
  import { open as openFileDialog } from '@tauri-apps/plugin-dialog';
  import Editor from '$lib/components/Editor.svelte';
  import ChangeRail from '$lib/components/ChangeRail.svelte';
  import AnnotationColumn from '$lib/components/AnnotationColumn.svelte';
  import AnnotationPopover from '$lib/components/AnnotationPopover.svelte';
  import ReferencePane from '$lib/components/ReferencePane.svelte';
  import SessionDrawer from '$lib/components/SessionDrawer.svelte';
  import TopBar from '$lib/components/shell/TopBar.svelte';
  import StatusBar from '$lib/components/shell/StatusBar.svelte';
  import HelpSheet from '$lib/components/shell/HelpSheet.svelte';
  import { createWritingRuleMatcher } from '$lib/utils/writing-rules.js';
  import {
    filename,
    filePath,
    originalContent,
    editedContent,
    generalNotes,
    hasChanges,
    diffResult,
    currentLine,
    annotations,
    annotationEntries,
    annotatedChangeIds,
    annotatedTargetIds,
    startTime,
    initializeWithContent,
    restoreFromSnapshot,
    updateContent,
    updateGeneralNotes,
    addAnnotation,
    updateAnnotation,
    removeAnnotation,
    setOriginalPlainText,
    originalPlainText,
    updatePlainText,
    flushPlainTextDebounce,
    editedPlainText,
    selectedChangeId,
    selectedTargetId,
    selectedChange,
    selectedTarget,
    selectedAnnotation,
    substantiveChanges,
    substantiveChangeGroups,
    trivialChanges,
    trivialChangeCount,
    visibleChanges,
    reviewTargets,
    resolvedReviewTargets,
    rationaleDrafts,
    documentEpoch,
    diffEpoch,
    renderEpoch,
    diffStatus,
    ensureTargetForChange,
    setSelectedTarget,
    startRationaleForTarget,
    updateRationaleDraftText,
    discardRationaleDraft,
    setReviewStatus,
    setSelectedChange,
    clearSelectedChange,
  } from '$lib/stores/review-session.js';
  import { generateBundle } from '$lib/utils/bundle.js';
  import { createAnnotationRecord, reanchorAnnotation } from '$lib/utils/annotations.js';
  import { computeDiff } from '$lib/utils/diff.js';
  import { computeSemanticChanges } from '$lib/utils/semantic-diff.js';

  // Local state
  let notesExpanded = $state(false);
  let compactLayout = $state(false);
  let referenceDrawerOpen = $state(false);
  let popoverVisible = $state(false);
  let popoverX = $state(0);
  let popoverY = $state(0);
  let popoverChangeId = $state('');
  let popoverText = $state('');
  let popoverDraft = $state('');
  let popoverAnnotationId = $state('');
  let popoverTargetId = $state('');
  /** @type {any} */
  let editorRef = $state(null);
  /** @type {any} */
  let changeRailRef = $state(null);
  /** @type {any} */
  let annotationColumnRef = $state(null);
  let selectedAnnotationId = $state(/** @type {string | null} */ (null));
  let reattachingAnnotationId = $state(/** @type {string | null} */ (null));
  let composerOpen = $state(false);
  let composerDraft = $state('');
  let composerDraftId = $state('');
  let composerTargetId = $state('');
  /** @type {Array<{ path: string, name: string, content: string }>} */
  let referenceFiles = $state([]);
  let activeReferenceIndex = $state(0);
  let cliBundleDir = '';
  let cliOutPath = '';
  let cliPrinciplesPath = '';
  let cliInitialPath = '';
  /** Panel state is the single source of truth; Focus mode derives from both panels being closed. */
  let railOpen = $state(true);
  let rationaleOpen = $state(true);
  let lastReviewPanels = { rail: true, rationale: true };
  let helpOpen = $state(false);

  const effectiveRationaleOpen = $derived(rationaleOpen && !compactLayout);
  const viewMode = $derived(
    /** @type {'review' | 'focus'} */ (!railOpen && !effectiveRationaleOpen ? 'focus' : 'review')
  );
  const showRail = $derived(railOpen);
  const showRationale = $derived(effectiveRationaleOpen);

  /** @param {'review' | 'focus'} nextMode */
  function setViewMode(nextMode) {
    if (nextMode === 'focus') {
      if (railOpen || rationaleOpen) {
        lastReviewPanels = { rail: railOpen, rationale: rationaleOpen };
      }
      railOpen = false;
      rationaleOpen = false;
      return;
    }
    const bothClosed = !lastReviewPanels.rail && !lastReviewPanels.rationale;
    railOpen = bothClosed ? true : lastReviewPanels.rail || compactLayout;
    rationaleOpen = bothClosed ? true : lastReviewPanels.rationale;
  }
  const titleParts = $derived.by(() => {
    const path = $filePath || '';
    const segments = path.split('/').filter(Boolean);
    return {
      name: $filename || segments.at(-1) || 'Untitled draft',
      folder: segments.length > 1 ? segments.at(-2) : '',
    };
  });
  /** @type {null | ((rationale: string) => string | null)} */
  let writingRuleMatcher = null;
  /** @type {null | (() => void)} */
  let closeRequestedUnlisten = null;
  let isProgrammaticClose = false;
  let isFinalizingClose = false;

  let homeDir = '';
  let sessionId = $state('');
  // Set once a session is finished or discarded. A late autosave must never
  // mark it active again, or the next launch offers to resume a done review.
  let sessionClosed = false;
  /** @type {Promise<void> | null} */
  let pendingAutosavePromise = null;
  let snapshotPath = $state('');
  let activeSessionStatePath = '';
  let autosaveState = $state('idle');
  const saveState = $derived(
    !sessionId ? 'none' : autosaveState === 'saving' ? 'saving' : autosaveState === 'error' ? 'error' : 'saved'
  );
  let isHydratingSnapshot = $state(false);
  let hasInitialDocument = $state(false);
  let degradedMode = $state(false);
  let errorNotice = $state('');
  let finishing = $state(false);
  const tauriAvailable = (() => {
    try {
      // @ts-expect-error present only in Tauri runtime
      return typeof window !== 'undefined' && !!window.__TAURI_INTERNALS__;
    } catch {
      return false;
    }
  })();
  /** @type {string[]} */
  let degradedReasons = $state([]);
  /** @type {ReturnType<typeof setTimeout> | null} */
  let autosaveTimeout = null;

  /** @type {null | { sessionId: string, snapshotPath: string, activeStatePath: string, snapshot: any, filePath: string, updatedAt: string | null }} */
  let recoveryCandidate = $state(null);

  const SNAPSHOT_VERSION = 2;
  const AUTOSAVE_DEBOUNCE_MS = 900;
  const REF_STORAGE_KEY = 'marginalia.references';

  const editCount = $derived.by(() => $visibleChanges?.length ?? 0);
  const railGroups = $derived.by(() => {
    const targetIdByChangeId = new Map();
    for (const target of $reviewTargets) {
      if (!target?.id || !Array.isArray(target.changeIds)) continue;
      for (const changeId of target.changeIds) {
        if (!targetIdByChangeId.has(changeId)) {
          targetIdByChangeId.set(changeId, target.id);
        }
      }
    }
    return $substantiveChangeGroups.map((group) => {
      let targetId = null;
      for (const changeId of group.changeIds || []) {
        const match = targetIdByChangeId.get(changeId);
        if (match) {
          targetId = match;
          break;
        }
      }
      return { ...group, targetId };
    });
  });
  const selectedAnnotationEntry = $derived.by(() => {
    if (selectedAnnotationId) {
      return $annotationEntries.find((entry) => entry.annotation.id === selectedAnnotationId) || null;
    }
    return $selectedAnnotation || null;
  });


  /**
   * Build a JSON status object for the hook to parse
   * @param {'reviewed' | 'cancelled' | 'error'} status
   * @param {boolean} changesMade
   * @param {string | null} bundlePath
   * @param {string | null} errorMessage
   */
  function buildStatus(status, changesMade, bundlePath, errorMessage = null) {
    /** @type {{ status: 'reviewed' | 'cancelled' | 'error', changes_made: boolean, bundle_path: string | null, session_duration_seconds: number, error?: string, degraded_mode?: boolean, degraded_reasons?: string[] }} */
    const statusObj = {
      status,
      changes_made: changesMade,
      bundle_path: bundlePath,
      session_duration_seconds: Math.round((Date.now() - $startTime.getTime()) / 1000)
    };
    if (errorMessage) {
      statusObj.error = errorMessage;
    }
    if (degradedMode) {
      statusObj.degraded_mode = true;
      statusObj.degraded_reasons = [...degradedReasons];
    }
    return JSON.stringify(statusObj, null, 2);
  }

  async function closeWindowSafely() {
    if (isProgrammaticClose) return;
    isProgrammaticClose = true;
    try {
      await invoke('close_window');
    } finally {
      isProgrammaticClose = false;
    }
  }

  /**
   * @param {string} reason
   * @param {string} [detail]
   */
  function enterDegradedMode(reason, detail = '') {
    degradedMode = true;
    setReviewStatus('degraded');
    const normalized = detail ? `${reason}: ${detail}` : reason;
    if (!degradedReasons.includes(normalized)) {
      degradedReasons = [...degradedReasons, normalized];
    }
  }

  function getDegradedSummaryNote() {
    if (!degradedMode || degradedReasons.length === 0) {
      return '';
    }
    const reasons = degradedReasons.map((reason) => `- ${reason}`).join('\n');
    return `Marginalia degraded mode: some review highlights were unavailable. Final text and notes were still captured.\n${reasons}`;
  }

  function createSessionId() {
    const now = Date.now().toString(36);
    const random = Math.random().toString(36).slice(2, 8);
    return `${now}-${random}`;
  }

  /** @param {string} baseHomeDir @param {string} nextSessionId */
  function computeSessionPaths(baseHomeDir, nextSessionId) {
    const root = `${baseHomeDir}/.marginalia/sessions`;
    return {
      rootDir: root,
      snapshotPath: `${root}/${nextSessionId}/snapshot.json`,
      activeStatePath: `${root}/active-session.json`,
    };
  }

  /** @param {string} path */
  async function readJsonFile(path) {
    try {
      const raw = await invoke('read_file', { path });
      return JSON.parse(raw);
    } catch {
      return null;
    }
  }

  /**
   * @param {string} path
   * @param {any} value
   */
  async function writeJsonFile(path, value) {
    await invoke('write_file', {
      path,
      content: JSON.stringify(value, null, 2),
    });
  }

  /**
   * @param {boolean} active
   * @param {string} reason
   */
  async function writeActiveSessionState(active, reason) {
    if (!activeSessionStatePath || !snapshotPath) return;
    try {
      await writeJsonFile(activeSessionStatePath, {
        version: SNAPSHOT_VERSION,
        active,
        reason,
        session_id: sessionId || null,
        file_path: $filePath,
        snapshot_path: snapshotPath,
        updated_at: new Date().toISOString(),
      });
    } catch (e) {
      console.warn('Failed to write active session state:', e);
    }
  }

  function clearAutosaveTimer() {
    if (autosaveTimeout) {
      clearTimeout(autosaveTimeout);
      autosaveTimeout = null;
    }
  }

  function clearPopoverState() {
    popoverVisible = false;
    popoverChangeId = '';
    popoverTargetId = '';
    popoverText = '';
    popoverDraft = '';
    popoverAnnotationId = '';
  }

  function getPendingAnnotationSnapshot() {
    if (composerOpen) {
      return {
        surface: 'column',
        target_id: composerTargetId || $selectedTargetId || selectedAnnotationEntry?.annotation.targetId || null,
        draft_id: composerDraftId || null,
        change_id: $selectedChangeId || selectedAnnotationEntry?.change?.id || null,
        annotation_id: selectedAnnotationId || selectedAnnotationEntry?.annotation.id || null,
        text: $selectedChange?.text || selectedAnnotationEntry?.annotation.target.excerpt || '',
        draft: composerDraft,
      };
    }

    if (popoverVisible && popoverChangeId) {
      return {
        surface: 'popover',
        target_id: popoverTargetId || null,
        change_id: popoverChangeId,
        annotation_id: popoverAnnotationId || null,
        text: popoverText,
        draft: popoverDraft,
      };
    }

    return null;
  }

  /**
   * @param {string} reason
   */
  async function persistSnapshot(reason) {
    if (sessionClosed || !snapshotPath || !sessionId || !hasInitialDocument || isHydratingSnapshot) return;
    autosaveState = 'saving';
    const writePromise = (async () => {
      try {
        const pendingAnnotation = getPendingAnnotationSnapshot();
        await writeJsonFile(snapshotPath, {
          version: SNAPSHOT_VERSION,
          session_id: sessionId,
          file_path: $filePath,
          filename: $filename,
          started_at: $startTime.toISOString(),
          snapshot_saved_at: new Date().toISOString(),
          reason,
          original_content: $originalContent,
          edited_content: $editedContent,
          original_plain_text: $originalPlainText,
          edited_plain_text: $editedPlainText,
          general_notes: $generalNotes,
          annotations: $annotations,
          review_targets: $reviewTargets,
          rationale_drafts: $rationaleDrafts,
          selected_change_id: $selectedChangeId,
          selected_target_id: $selectedTargetId,
          selected_annotation_id: selectedAnnotationId,
          document_epoch: $documentEpoch,
          diff_epoch: $diffEpoch,
          render_epoch: $renderEpoch,
          diff_status: $diffStatus,
          pending_annotation: pendingAnnotation,
          session_drawer_open: notesExpanded,
          degraded_mode: degradedMode,
          degraded_reasons: [...degradedReasons],
          cli_options: {
            bundle_dir: cliBundleDir || null,
            out_path: cliOutPath || null,
            principles_path: cliPrinciplesPath || null,
          },
        });
        if (sessionClosed) return;
        await writeActiveSessionState(true, 'autosave');
        autosaveState = 'saved';
      } catch (e) {
        autosaveState = 'error';
        console.error('Autosave failed:', e);
      }
    })();
    pendingAutosavePromise = writePromise;
    await writePromise;
    if (pendingAutosavePromise === writePromise) {
      pendingAutosavePromise = null;
    }
  }

  /**
   * @param {string} reason
   */
  function scheduleAutosave(reason) {
    if (sessionClosed || !snapshotPath || !sessionId || !hasInitialDocument || isHydratingSnapshot) return;
    clearAutosaveTimer();
    autosaveTimeout = setTimeout(() => {
      persistSnapshot(reason).catch((e) => {
        console.error('Autosave scheduling failure:', e);
      });
    }, AUTOSAVE_DEBOUNCE_MS);
  }

  async function ensureHomeDir() {
    if (homeDir) return homeDir;
    try {
      homeDir = await invoke('get_home_dir');
    } catch (e) {
      console.error('Failed to resolve home directory for session snapshots:', e);
      homeDir = '';
    }
    return homeDir;
  }

  /**
   * @param {string} newSessionId
   */
  async function activateSession(newSessionId) {
    const resolvedHome = await ensureHomeDir();
    if (!resolvedHome) return;

    const paths = computeSessionPaths(resolvedHome, newSessionId);
    sessionClosed = false;
    sessionId = newSessionId;
    snapshotPath = paths.snapshotPath;
    activeSessionStatePath = paths.activeStatePath;
    await writeActiveSessionState(true, 'session-start');
    await persistSnapshot('session-start');
  }

  /**
   * @param {string} reason
   */
  async function deactivateSession(reason) {
    sessionClosed = true;
    clearAutosaveTimer();
    if (pendingAutosavePromise) {
      await pendingAutosavePromise;
    }
    await writeActiveSessionState(false, reason);
  }

  async function maybeLoadRecoveryCandidate() {
    const resolvedHome = await ensureHomeDir();
    if (!resolvedHome) return null;

    const { activeStatePath } = computeSessionPaths(resolvedHome, 'placeholder');
    const activeState = await readJsonFile(activeStatePath);
    if (!activeState || activeState.active !== true || !activeState.snapshot_path) {
      return null;
    }

    const snapshot = await readJsonFile(activeState.snapshot_path);
    if (!snapshot) {
      // Snapshot missing; clear active marker so it does not block future launches.
      try {
        await writeJsonFile(activeStatePath, {
          version: SNAPSHOT_VERSION,
          active: false,
          reason: 'stale-active-pointer',
          updated_at: new Date().toISOString(),
        });
      } catch (e) {
        console.warn('Failed to clear stale active session pointer:', e);
      }
      return null;
    }

    return {
      sessionId: activeState.session_id || snapshot.session_id || '',
      snapshotPath: activeState.snapshot_path,
      activeStatePath,
      snapshot,
      filePath: snapshot.file_path || activeState.file_path || '',
      updatedAt: snapshot.snapshot_saved_at || activeState.updated_at || null,
    };
  }

  /** @param {string} path */
  async function loadDocumentFromPath(path) {
    const content = await invoke('read_file', { path });
    errorNotice = '';
    degradedMode = false;
    degradedReasons = [];
    notesExpanded = false;
    referenceDrawerOpen = false;
    composerOpen = false;
    composerDraft = '';
    composerDraftId = '';
    composerTargetId = '';
    selectedAnnotationId = null;
    reattachingAnnotationId = null;
    clearPopoverState();
    clearSelectedChange();
    initializeWithContent(path, content);
    hasInitialDocument = true;
    // If editor is already mounted, push new content explicitly
    editorRef?.setContent?.(content, { resetBaseline: true });
    await activateSession(createSessionId());
  }

  // Sample content for testing (when no CLI file is provided)
  const sampleContent = `# Draft: Product Brief

## What this is

This is a working draft. Mark it up. Leave short rationales. Press Esc.

## The problem

Right now, the feedback loop is slow and ambiguous. I want a tighter loop that preserves intent.

## Proposed solution

Open a lightweight review surface directly from the CLI session, capture edits + intent, and hand the agent a structured summary it can apply.

## Notes

  Avoid hedging. No filler. Say what we mean and quantify the miss.`;

  onMount(() => {
    if (!tauriAvailable) return;

    /** @type {() => void} */
    let cleanup = () => {};
    let unmounted = false;

    const init = async () => {
      updateLayoutMode();

      try {
        const glassEnabled = await invoke('is_glass_enabled');
        if (glassEnabled) {
          document.documentElement.classList.add('tauri-glass');
        }
      } catch {
        // Fallback to solid surfaces when native glass is unavailable.
      }

      // Check for CLI options and load initial document (or recovery prompt)
      try {
        const cliOptions = await invoke('get_cli_options');
        cliInitialPath = cliOptions?.filePath || '';
        cliBundleDir = cliOptions?.bundleDir || '';
        cliOutPath = cliOptions?.outPath || '';
        cliPrinciplesPath = cliOptions?.principlesPath || '';
        await ensureHomeDir();
        if (cliPrinciplesPath) {
          await loadWritingRules(cliPrinciplesPath);
        }

        recoveryCandidate = await maybeLoadRecoveryCandidate();
        if (!recoveryCandidate) {
          if (cliInitialPath) {
            await loadDocumentFromPath(cliInitialPath);
          } else {
            // No CLI file - show file picker
            const picked = await pickAndLoadFile();
            if (!picked) {
              // User cancelled - use sample content for demo
              degradedMode = false;
              degradedReasons = [];
              initializeWithContent('/test/draft.md', sampleContent);
              hasInitialDocument = true;
              await activateSession(createSessionId());
            }
          }
        }
      } catch (e) {
        console.error('Error loading file:', e);
        // Fallback to sample content
        degradedMode = false;
        degradedReasons = [];
        initializeWithContent('/test/draft.md', sampleContent);
        hasInitialDocument = true;
        await activateSession(createSessionId());
      }

      // Intercept standard macOS close actions and finalize safely before exit.
      closeRequestedUnlisten = await getCurrentWindow().onCloseRequested(async (event) => {
        if (isProgrammaticClose) {
          return;
        }
        event.preventDefault();
        if (isFinalizingClose) {
          return;
        }
        isFinalizingClose = true;
        try {
          await handleDone();
        } finally {
          isFinalizingClose = false;
        }
      });

      window.addEventListener('resize', updateLayoutMode);

      await restoreReferenceFiles();

      return () => {
        clearAutosaveTimer();
        window.removeEventListener('resize', updateLayoutMode);
        if (closeRequestedUnlisten) {
          closeRequestedUnlisten();
        }
      };
    };

    init()
      .then((teardown) => {
        if (typeof teardown !== 'function') return;
        if (unmounted) {
          teardown();
        } else {
          cleanup = teardown;
        }
      })
      .catch((e) => {
        console.error('Error initializing app:', e);
      });

    return () => {
      unmounted = true;
      cleanup();
    };
  });

  function updateLayoutMode() {
    if (typeof window === 'undefined') return;
    const nextCompactLayout = window.innerWidth < 1180;
    const leavingCompactLayout = compactLayout && !nextCompactLayout;
    compactLayout = nextCompactLayout;
    if (!compactLayout) {
      referenceDrawerOpen = false;
      if (leavingCompactLayout && popoverVisible) {
        if (popoverDraft.trim() || popoverAnnotationId) {
          composerOpen = true;
          composerDraft = popoverDraft;
          selectedAnnotationId = popoverAnnotationId || selectedAnnotationId;
          setSelectedChange(popoverChangeId || $selectedChangeId);
        }
        clearPopoverState();
      }
    }
  }

  $effect(() => {
    // Trigger autosave on non-keystroke session state changes.
    // Keystroke-driven autosave is handled directly in handleContentChange.
    $generalNotes;
    $annotations;
    $reviewTargets;
    $rationaleDrafts;
    $selectedChangeId;
    $selectedTargetId;
    selectedAnnotationId;
    notesExpanded;
    composerOpen;
    composerDraft;
    composerDraftId;
    composerTargetId;
    popoverVisible;
    popoverChangeId;
    popoverTargetId;
    popoverDraft;
    popoverAnnotationId;
    if (!sessionId || !snapshotPath || !hasInitialDocument || isHydratingSnapshot) return;
    scheduleAutosave('state-change');
  });

  $effect(() => {
    if ($selectedChangeId && !$selectedChange) {
      if (!selectedAnnotationEntry || selectedAnnotationEntry.status !== 'stale') {
        clearSelectedChange();
      }
    }
  });

  $effect(() => {
    $annotationEntries;
    $selectedChange;
    $selectedAnnotation;
    composerOpen;
    if (composerOpen || reattachingAnnotationId) return;

    if ($selectedChange) {
      selectedAnnotationId = $selectedAnnotation?.annotation.id || null;
      return;
    }

    if (selectedAnnotationId) {
      const existing = $annotationEntries.find((entry) => entry.annotation.id === selectedAnnotationId);
      if (!existing || existing.status === 'active') {
        selectedAnnotationId = null;
      }
    }
  });

  /** @param {string} principlesPath */
  async function loadWritingRules(principlesPath) {
    if (!principlesPath) return;
    try {
      const rulesText = await invoke('read_file', { path: principlesPath });
      const matcher = createWritingRuleMatcher(rulesText);
      writingRuleMatcher = matcher.match;
      if (!cliPrinciplesPath) {
        cliPrinciplesPath = principlesPath;
      }
    } catch (e) {
      console.warn('WRITING.md not available for rule matching:', e);
    }
  }

  /**
   * @param {string[]} paths
   */
  function saveReferencePaths(paths) {
    if (typeof localStorage === 'undefined') return;
    localStorage.setItem(REF_STORAGE_KEY, JSON.stringify(paths));
  }

  /**
   * @returns {string[]}
   */
  function loadReferencePaths() {
    if (typeof localStorage === 'undefined') return [];
    try {
      const raw = localStorage.getItem(REF_STORAGE_KEY);
      if (!raw) return [];
      const parsed = JSON.parse(raw);
      return Array.isArray(parsed) ? parsed.filter((p) => typeof p === 'string') : [];
    } catch (e) {
      console.warn('Failed to read reference files from storage:', e);
      return [];
    }
  }

  /**
   * @param {string} filePath
   */
  async function addReferenceFile(filePath) {
    if (!filePath) return;
    try {
      const content = await invoke('read_file', { path: filePath });
      const name = filePath.split('/').pop() || filePath;
      const updated = [
        { path: filePath, name, content },
        ...referenceFiles.filter((ref) => ref.path !== filePath),
      ].slice(0, 3);
      referenceFiles = updated;
      activeReferenceIndex = 0;
      saveReferencePaths(updated.map((ref) => ref.path));
    } catch (e) {
      console.error('Failed to load reference file:', e);
    }
  }

  async function restoreReferenceFiles() {
    const paths = loadReferencePaths();
    if (paths.length === 0) return;
    const loaded = [];
    for (const path of paths) {
      try {
        const content = await invoke('read_file', { path });
        const name = path.split('/').pop() || path;
        loaded.push({ path, name, content });
      } catch (e) {
        console.warn(`Reference file missing or unreadable: ${path}`);
      }
    }
    if (loaded.length > 0) {
      referenceFiles = loaded.slice(0, 3);
      activeReferenceIndex = 0;
    }
  }

  /**
   * Show file picker and load the selected file
   * @returns {Promise<boolean>} true if a file was loaded, false if cancelled
   */
  async function pickAndLoadFile() {
    try {
      /** @type {any} */
      const selected = await openFileDialog({
        multiple: false,
        filters: [{
          name: 'Markdown',
          extensions: ['md', 'markdown', 'txt']
        }]
      });

      if (selected) {
        const selectedPath = typeof selected === 'string' ? selected : selected.path;
        if (!selectedPath) return false;
        if (sessionId && hasInitialDocument) {
          await deactivateSession('switched-file');
        }
        await loadDocumentFromPath(selectedPath);
        return true;
      }
      return false;
    } catch (e) {
      console.error('Error picking file:', e);
      errorNotice = `Could not open file: ${e instanceof Error ? e.message : String(e)}`;
      return false;
    }
  }

  /**
   * Show file picker and add as a reference file
   * @returns {Promise<boolean>} true if a file was loaded, false if cancelled
   */
  async function pickReferenceFile() {
    try {
      /** @type {any} */
      const selected = await openFileDialog({
        multiple: false,
        filters: [{
          name: 'Markdown',
          extensions: ['md', 'markdown', 'txt']
        }]
      });

      if (selected) {
        const filePath = typeof selected === 'string' ? selected : selected.path;
        if (filePath) {
          await addReferenceFile(filePath);
          return true;
        }
      }
      return false;
    } catch (e) {
      console.error('Error picking reference file:', e);
      return false;
    }
  }

  async function resumeRecoveredSession() {
    if (!recoveryCandidate) return;

    degradedMode = false;
    degradedReasons = [];
    isHydratingSnapshot = true;
    clearAutosaveTimer();
    const snapshot = recoveryCandidate.snapshot;

    degradedMode = snapshot?.degraded_mode === true;
    degradedReasons = Array.isArray(snapshot?.degraded_reasons)
      ? [...snapshot.degraded_reasons]
      : [];

    if (snapshot?.cli_options) {
      cliBundleDir = snapshot.cli_options.bundle_dir || cliBundleDir;
      cliOutPath = snapshot.cli_options.out_path || cliOutPath;
      cliPrinciplesPath = snapshot.cli_options.principles_path || cliPrinciplesPath;
    }
    if (cliPrinciplesPath) {
      await loadWritingRules(cliPrinciplesPath);
    }

    restoreFromSnapshot({
      filePath: snapshot.file_path || recoveryCandidate.filePath || '',
      filename: snapshot.filename || null,
      originalContent: snapshot.original_content || '',
      editedContent: snapshot.edited_content || '',
      originalPlainText: snapshot.original_plain_text || '',
      editedPlainText: snapshot.edited_plain_text || '',
      generalNotes: snapshot.general_notes || '',
      annotations: snapshot.annotations || [],
      reviewTargets: snapshot.review_targets || [],
      rationaleDrafts: snapshot.rationale_drafts || {},
      startedAt: snapshot.started_at || null,
      selectedChangeId: snapshot.selected_change_id || null,
      selectedTargetId: snapshot.selected_target_id || null,
      documentEpoch: snapshot.document_epoch || 0,
      diffEpoch: snapshot.diff_epoch || 0,
      renderEpoch: snapshot.render_epoch || 0,
      diffStatus: snapshot.diff_status || 'clean',
    });

    selectedAnnotationId =
      typeof snapshot.selected_annotation_id === 'string' && snapshot.selected_annotation_id.length > 0
        ? snapshot.selected_annotation_id
        : null;
    composerOpen = false;
    composerDraft = '';
    notesExpanded = snapshot.session_drawer_open === true;
    referenceDrawerOpen = false;
    clearPopoverState();

    const pendingAnnotation = snapshot.pending_annotation;
    if (pendingAnnotation && typeof pendingAnnotation.draft === 'string' && pendingAnnotation.draft.length > 0) {
      if (typeof pendingAnnotation.annotation_id === 'string' && pendingAnnotation.annotation_id.length > 0) {
        selectedAnnotationId = pendingAnnotation.annotation_id;
      }
      if (typeof pendingAnnotation.change_id === 'string' && pendingAnnotation.change_id.length > 0) {
        setSelectedChange(pendingAnnotation.change_id);
      }
      if (typeof pendingAnnotation.target_id === 'string' && pendingAnnotation.target_id.length > 0) {
        composerTargetId = pendingAnnotation.target_id;
        setSelectedTarget(pendingAnnotation.target_id);
      }
      if (typeof pendingAnnotation.draft_id === 'string' && pendingAnnotation.draft_id.length > 0) {
        composerDraftId = pendingAnnotation.draft_id;
      }
      if (compactLayout && pendingAnnotation.surface === 'popover' && pendingAnnotation.change_id) {
        popoverX = 120;
        popoverY = 120;
        popoverChangeId = pendingAnnotation.change_id;
        popoverTargetId = pendingAnnotation.target_id || '';
        popoverText = pendingAnnotation.text || '';
        popoverDraft = pendingAnnotation.draft;
        popoverAnnotationId = pendingAnnotation.annotation_id || '';
        popoverVisible = true;
      } else {
        composerOpen = true;
        composerDraft = pendingAnnotation.draft;
      }
    }

    hasInitialDocument = true;
    sessionClosed = false;
    sessionId = recoveryCandidate.sessionId || createSessionId();
    snapshotPath = recoveryCandidate.snapshotPath;
    activeSessionStatePath = recoveryCandidate.activeStatePath;
    recoveryCandidate = null;
    isHydratingSnapshot = false;

    await writeActiveSessionState(true, 'recovered');
    await persistSnapshot('recovered-resume');

    const restoredContent = snapshot.edited_content || snapshot.original_content || '';
    editorRef?.setContent?.(restoredContent);
  }

  async function discardRecoveredSession() {
    if (recoveryCandidate) {
      activeSessionStatePath = recoveryCandidate.activeStatePath;
      sessionId = recoveryCandidate.sessionId || '';
      snapshotPath = recoveryCandidate.snapshotPath;
      await deactivateSession('discarded-recovery');
      recoveryCandidate = null;
    }

    if (hasInitialDocument) return;

    if (cliInitialPath) {
      try {
        await loadDocumentFromPath(cliInitialPath);
        return;
      } catch (e) {
        console.error('Failed to load CLI file after discard:', e);
      }
    }

    const picked = await pickAndLoadFile();
    if (!picked) {
      degradedMode = false;
      degradedReasons = [];
      initializeWithContent('/test/draft.md', sampleContent);
      hasInitialDocument = true;
      await activateSession(createSessionId());
    }
  }

  async function handleDone() {
    if (finishing) return;
    finishing = true;
    errorNotice = '';
    try {
      await finishReview();
    } finally {
      finishing = false;
    }
  }

  async function finishReview() {
    setReviewStatus('finalizing');
    flushPlainTextDebounce();
    await persistSnapshot('done-invoked');
    const changesMade = $hasChanges;
    const hasNotes = typeof $generalNotes === 'string' && $generalNotes.trim().length > 0;
    const hasAnnotations = Array.isArray($annotations) && $annotations.length > 0;
    const feedbackProvided = changesMade || hasNotes || hasAnnotations;

    // No feedback case - write status and close
    if (!feedbackProvided) {
      try {
        if (cliOutPath) {
          await invoke('write_file', {
            path: cliOutPath,
            content: buildStatus('reviewed', false, null)
          });
        }
        await deactivateSession('reviewed-no-feedback');
        await closeWindowSafely();
      } catch (e) {
        console.error('Error closing window:', e);
      }
      return;
    }

    // Prefer plain text (what the user sees) to keep change IDs aligned with annotations.
    const originalTextForDiff = $originalPlainText || $originalContent || '';
    const editedTextForDiff = $editedPlainText || $editedContent || '';
    /** @type {any} */
    let diffForBundle = $diffResult;
    const diffIsStale =
      !diffForBundle ||
      diffForBundle._editedText !== editedTextForDiff ||
      (changesMade && diffForBundle.changes.length === 0);
    if (diffIsStale) {
      try {
        diffForBundle = computeDiff(originalTextForDiff, editedTextForDiff);
      } catch (e) {
        enterDegradedMode('bundle_diff_generation_failed', e instanceof Error ? e.message : String(e));
        diffForBundle = { changes: [], deletions: 0, insertions: 0 };
      }
    }
    if (!diffForBundle) {
      enterDegradedMode('bundle_diff_unavailable');
      diffForBundle = { changes: [], deletions: 0, insertions: 0 };
    }

    /** @type {import('$lib/utils/semantic-diff.js').SemanticChange[]} */
    let semanticChanges = [];
    try {
      semanticChanges = computeSemanticChanges($originalContent || '', $editedContent || '');
    } catch (e) {
      enterDegradedMode('semantic_diff_generation_failed', e instanceof Error ? e.message : String(e));
      semanticChanges = [];
    }

    const degradedSummary = getDegradedSummaryNote();
    const mergedGeneralNotes = [$generalNotes, degradedSummary]
      .map((entry) => (entry || '').trim())
      .filter(Boolean)
      .join('\n\n');

    /** @type {{ bundleName: string, files: Record<string, string> }} */
    const bundle = await generateBundle({
      filePath: $filePath,
      originalContent: $originalContent,
      editedContent: $editedContent,
      diffResult: diffForBundle,
      semanticChanges,
      annotations: $annotationEntries,
      reviewTargets: $resolvedReviewTargets,
      generalNotes: mergedGeneralNotes,
      startTime: $startTime,
      principlesPath: cliPrinciplesPath || null,
    });

    try {
      const resolvedHome = await ensureHomeDir();
      const bundleDir = cliBundleDir || `${resolvedHome}/.marginalia/bundles`;

      const savedPath = await invoke('save_bundle', {
        bundleDir,
        bundleName: bundle.bundleName,
        files: bundle.files,
      });

      if (cliOutPath) {
        await invoke('write_file', {
          path: cliOutPath,
          content: buildStatus('reviewed', feedbackProvided, savedPath)
        });
      }

      await deactivateSession('reviewed-with-feedback');
      await closeWindowSafely();
    } catch (e) {
      setReviewStatus(degradedMode ? 'degraded' : 'reviewing');
      console.error('Error saving bundle:', e);
      const errorMessage = e instanceof Error ? e.message : String(e);
      errorNotice = `Could not save review bundle: ${errorMessage}. Your edits are still open.`;
      if (cliOutPath) {
        try {
          await invoke('write_file', {
            path: cliOutPath,
            content: buildStatus('error', false, null, errorMessage)
          });
        } catch (writeErr) {
          console.error('Failed to write error status:', writeErr);
        }
      }
    }
  }

  /** @param {KeyboardEvent} event */
  function handleKeydown(event) {
    if (!tauriAvailable) return;
    if (recoveryCandidate) {
      if (event.key === 'Escape') {
        event.preventDefault();
      }
      return;
    }
    // Fields that handle their own keys (the rationale composer) mark the event.
    if (event.defaultPrevented) return;

    if (event.key === 'Escape') {
      event.preventDefault();
      closeTopLayerOrFinish();
      return;
    }
    if (!event.metaKey) return;

    const key = event.key.toLowerCase();
    if (key === 'enter') {
      event.preventDefault();
      handleDone();
    } else if (key === 'g') {
      event.preventDefault();
      notesExpanded = !notesExpanded;
    } else if (key === '/') {
      event.preventDefault();
      handleAnnotationShortcut();
    } else if (key === ']') {
      event.preventDefault();
      stepChange(1);
    } else if (key === '[') {
      event.preventDefault();
      stepChange(-1);
    } else if (key === '\\') {
      event.preventDefault();
      railOpen = !railOpen;
    } else if (event.shiftKey && key === 'f') {
      event.preventDefault();
      setViewMode(viewMode === 'focus' ? 'review' : 'focus');
    } else if (key === '1' && !event.shiftKey && !event.altKey) {
      event.preventDefault();
      railOpen = true;
      queueMicrotask(() => changeRailRef?.focus?.());
    } else if (key === '2' && !event.shiftKey && !event.altKey) {
      event.preventDefault();
      editorRef?.focus?.();
    } else if (key === '3' && !event.shiftKey && !event.altKey) {
      event.preventDefault();
      rationaleOpen = true;
      queueMicrotask(() => annotationColumnRef?.focus?.());
    } else if (event.shiftKey && key === 'r') {
      event.preventDefault();
      rationaleOpen = !rationaleOpen;
    } else if (event.shiftKey && key === 'o') {
      event.preventDefault();
      toggleReferenceSurface();
    } else if (key === 'o') {
      event.preventDefault();
      pickAndLoadFile();
    }
  }

  /** Escape peels one layer at a time; with nothing open it finishes the review. */
  function closeTopLayerOrFinish() {
    if (helpOpen) {
      helpOpen = false;
    } else if (popoverVisible) {
      clearPopoverState();
    } else if (referenceDrawerOpen) {
      referenceDrawerOpen = false;
    } else if (reattachingAnnotationId) {
      reattachingAnnotationId = null;
    } else if (composerOpen) {
      closeComposer({ returnFocus: true });
    } else if (notesExpanded) {
      notesExpanded = false;
    } else {
      handleDone();
    }
  }

  /** @param {string} id */
  function handleShortcut(id) {
    if (id === 'rationale') handleAnnotationShortcut();
    else if (id === 'notes') notesExpanded = !notesExpanded;
    else if (id === 'references') toggleReferenceSurface();
    else if (id === 'undo') editorRef?.undo?.();
  }

  /** @param {string} content */
  function handleContentChange(content) {
    updateContent(content);
    scheduleAutosave('content-change');
  }

  /** @param {string} text */
  function handleInitialRender(text) {
    if (!text) return;
    const isPristineDocument =
      $editedContent === $originalContent && $annotations.length === 0 && !$generalNotes;
    if (!$originalPlainText || isPristineDocument) {
      setOriginalPlainText(text);
    } else if (!$editedPlainText) {
      updatePlainText(text);
    }
  }

  async function toggleReferenceSurface() {
    if (referenceFiles.length === 0) {
      const picked = await pickReferenceFile();
      if (!picked) return;
    }

    referenceDrawerOpen = !referenceDrawerOpen;
  }

  function focusAnnotationComposer() {
    queueMicrotask(() => {
      annotationColumnRef?.focusComposer?.();
    });
  }

  function closeComposer({ discardDraft = true, returnFocus = false } = {}) {
    if (discardDraft && composerDraftId) {
      discardRationaleDraft(composerDraftId);
    }
    composerOpen = false;
    composerDraft = '';
    composerDraftId = '';
    composerTargetId = '';
    if (returnFocus) {
      queueMicrotask(() => editorRef?.focus?.());
    }
  }

  /**
   * Step through substantive change groups (or all visible changes) in document order.
   * @param {1 | -1} direction
   */
  function stepChange(direction) {
    const items =
      railGroups.length > 0
        ? railGroups.map((group) => group.changes?.[0]).filter(Boolean)
        : [...($visibleChanges || [])].sort((a, b) => a.editedOffset - b.editedOffset);
    if (items.length === 0) return;

    const currentIndex = $selectedChangeId
      ? items.findIndex((item) => item.id === $selectedChangeId)
      : -1;
    const nextIndex =
      currentIndex < 0
        ? direction > 0
          ? 0
          : items.length - 1
        : (currentIndex + direction + items.length) % items.length;
    selectChange(items[nextIndex], { openPopover: false });
  }

  /**
   * @param {import('$lib/utils/diff.js').Change} change
   */
  function findActiveAnnotationForChange(change) {
    return (
      $annotationEntries.find(
        (entry) =>
          entry.status === 'active' &&
          (entry.change?.id === change.id ||
            ($selectedTargetId && entry.annotation?.targetId === $selectedTargetId))
      ) || null
    );
  }

  /**
   * @param {import('$lib/utils/diff.js').Change | null} change
   * @param {{ x?: number, y?: number, openPopover?: boolean }} [options]
   */
  function selectChange(change, options = {}) {
    if (!change) return;

    if (reattachingAnnotationId) {
      completeReattach(reattachingAnnotationId, change);
      return;
    }

    const { x = NaN, y = NaN, openPopover = compactLayout } = options;
    if (composerOpen && $selectedChangeId && $selectedChangeId !== change.id) {
      closeComposer();
    }
    setSelectedChange(change.id);
    const existing = findActiveAnnotationForChange(change);
    selectedAnnotationId = existing?.annotation.id || null;
    editorRef?.scrollToChange?.(change.id);

    if (compactLayout) {
      if (openPopover) {
        openChangePopover(change, x, y);
      }
      return;
    }

    clearPopoverState();
    referenceDrawerOpen = false;
  }

  /**
   * @param {import('$lib/utils/diff.js').Change | null} change
   * @param {number} [x]
   * @param {number} [y]
   */
  function openChangePopover(change, x = NaN, y = NaN) {
    if (!change) return;
    const target = ensureTargetForChange(change);
    const existingAnnotation = $annotationEntries.find(
      (entry) =>
        entry.status === 'active' &&
        (entry.change?.id === change.id ||
          (target?.id && entry.annotation?.targetId === target.id))
    );

    popoverX = Number.isFinite(x) ? x : 120;
    popoverY = Number.isFinite(y) ? y : 120;
    popoverChangeId = change.id;
    popoverTargetId = target?.id || '';
    popoverText = change.text;
    popoverDraft = existingAnnotation?.annotation.rationale || '';
    popoverAnnotationId = existingAnnotation?.annotation.id || '';
    popoverVisible = true;
  }

  /**
   * @param {number} line
   * @returns {import('$lib/utils/diff.js').Change | null}
   */
  function findNearestChange(line) {
    if (!$visibleChanges || $visibleChanges.length === 0) return null;
    let nearest = null;
    let bestDistance = Number.POSITIVE_INFINITY;
    for (const change of $visibleChanges) {
      const distance = Math.abs((change.location?.line ?? 1) - line);
      if (distance < bestDistance) {
        bestDistance = distance;
        nearest = change;
      }
    }
    return nearest;
  }

  function handleAnnotationShortcut() {
    const nearest = $selectedChange || findNearestChange($currentLine ?? 1);
    if (!nearest) return;

    // Avoid resetting in-progress typing if Cmd+/ is pressed while already composing for this edit.
    if (!compactLayout && composerOpen && $selectedChangeId === nearest.id) {
      rationaleOpen = true;
      focusAnnotationComposer();
      return;
    }

    selectChange(nearest, { openPopover: compactLayout });
    if (compactLayout) return;
    // The composer lives in the rationale panel, so make sure it is on screen.
    rationaleOpen = true;
    handleStartCompose();
  }

  /** @param {any} group @param {number} x @param {number} y */
  function handleRailGroupSelect(group, x, y) {
    const change = group?.changes?.[0] || null;
    if (!change) return;
    selectChange(change, { x, y, openPopover: compactLayout });
  }

  /**
   * @param {string} changeId
   * @param {string} text
   * @param {number} x
   * @param {number} y
   * @param {{ changeType: 'deletion' | 'insertion', altKey: boolean }} [meta]
   */
  function handleEditorChangeClick(changeId, text, x, y, meta) {
    const change = $visibleChanges?.find((item) => item.id === changeId) || null;
    // Bare clicks on insertions keep caret editing in compact layout too;
    // only deletion widgets or Alt-click open the rationale popover.
    const shouldOpenPopover =
      compactLayout && (meta?.changeType === 'deletion' || meta?.altKey === true);

    if (change) {
      selectChange(change, { x, y, openPopover: shouldOpenPopover });
      return;
    }
    if (shouldOpenPopover) {
      openChangePopover(
        {
          id: changeId,
          type: meta?.changeType || 'insertion',
          text,
          editedOffset: 0,
          location: { line: $currentLine ?? 1, col: 0 },
        },
        x,
        y
      );
    }
  }

  /** @param {string} annotationId @param {number} x @param {number} y */
  function handleAnchorSelect(annotationId, x, y) {
    const entry = $annotationEntries.find((item) => item.annotation.id === annotationId) || null;
    if (!entry) return;
    reattachingAnnotationId = null;
    selectedAnnotationId = annotationId;
    if (entry.status === 'active' && entry.change) {
      selectChange(entry.change, { x, y, openPopover: compactLayout });
      return;
    }
    clearSelectedChange();
  }

  /** @param {string} annotationId */
  function handleAnnotationListSelect(annotationId) {
    const entry = $annotationEntries.find((item) => item.annotation.id === annotationId) || null;
    if (!entry) return;

    reattachingAnnotationId = null;
    selectedAnnotationId = annotationId;
    closeComposer();

    if (entry.status === 'active' && entry.change) {
      selectChange(entry.change, { openPopover: compactLayout });
      return;
    }

    clearSelectedChange();
    referenceDrawerOpen = false;
  }

  function handleStartCompose() {
    const activeChange = $selectedChange || selectedAnnotationEntry?.change || null;
    if (!activeChange && !selectedAnnotationEntry) return;

    reattachingAnnotationId = null;
    const target =
      (selectedAnnotationEntry?.annotation.targetId &&
        $reviewTargets.find((item) => item.id === selectedAnnotationEntry.annotation.targetId)) ||
      $selectedTarget ||
      (activeChange ? ensureTargetForChange(activeChange) : null);
    if (!target) return;

    const initialDraft = selectedAnnotationEntry?.annotation.rationale || '';
    const draft = startRationaleForTarget(target.id, initialDraft);
    composerOpen = true;
    composerDraft = initialDraft;
    composerTargetId = target.id;
    composerDraftId = draft?.id || '';

    if (activeChange) {
      selectedAnnotationId =
        selectedAnnotationEntry?.annotation.id ||
        findActiveAnnotationForChange(activeChange)?.annotation.id ||
        null;
    }

    if (!compactLayout) {
      focusAnnotationComposer();
    }
  }

  /** @param {string} value */
  function handleComposeDraftInput(value) {
    composerDraft = value;
    if (composerDraftId) {
      updateRationaleDraftText(composerDraftId, value);
    }
  }

  /**
   * @param {{ existing: any, change: import('$lib/utils/diff.js').Change | null, target: any, rationale: string }} params
   */
  function saveAnnotationForTarget({ existing, change, target, rationale }) {
    const matchedRule = writingRuleMatcher ? writingRuleMatcher(rationale) : null;

    if (existing) {
      updateAnnotation(existing.annotation.id, {
        targetId: target?.id || existing.annotation.targetId || null,
        targetKind: target?.kind || existing.annotation.targetKind || null,
        targetSnapshot: target?.descriptor || existing.annotation.targetSnapshot || null,
        rationale,
        matchedRule,
        resolution: {
          status: target?.status === 'stale' ? 'stale' : 'active',
          strategy: target?.resolution?.strategy || 'exact',
          confidence: target?.resolution?.confidence ?? 1,
          staleReason: target?.resolution?.staleReason || null,
        },
        updatedAt: new Date().toISOString(),
      });
      selectedAnnotationId = existing.annotation.id;
      return;
    }

    if (!change && !target) return;

    const annotation = createAnnotationRecord({
      change,
      editedText: $editedPlainText || $editedContent || '',
      rationale,
      matchedRule,
      reviewTarget: target,
    });
    addAnnotation(annotation);
    selectedAnnotationId = annotation.id;
  }

  function handleSaveCompose() {
    const rationale = composerDraft.trim();
    if (!rationale) return;

    const currentChange = $selectedChange || selectedAnnotationEntry?.change || null;
    const target =
      (composerTargetId && $reviewTargets.find((item) => item.id === composerTargetId)) ||
      $selectedTarget ||
      (currentChange ? ensureTargetForChange(currentChange) : null);

    saveAnnotationForTarget({
      existing: selectedAnnotationEntry,
      change: currentChange,
      target,
      rationale,
    });
    closeComposer({ discardDraft: true, returnFocus: true });
  }

  function handleRemoveSelected() {
    const annotationId = selectedAnnotationEntry?.annotation.id || popoverAnnotationId || null;
    if (!annotationId) return;
    removeAnnotation(annotationId);
    if (selectedAnnotationId === annotationId) {
      selectedAnnotationId = null;
    }
    if (reattachingAnnotationId === annotationId) {
      reattachingAnnotationId = null;
    }
    if (popoverAnnotationId === annotationId) {
      clearPopoverState();
    }
    closeComposer();
  }

  function handleStartReattach() {
    if (!selectedAnnotationEntry || selectedAnnotationEntry.status !== 'stale') return;
    reattachingAnnotationId = selectedAnnotationEntry.annotation.id;
  }

  /**
   * @param {string} annotationId
   * @param {import('$lib/utils/diff.js').Change} change
   */
  function completeReattach(annotationId, change) {
    const entry = $annotationEntries.find((item) => item.annotation.id === annotationId) || null;
    reattachingAnnotationId = null;
    if (!entry) return;

    const target = ensureTargetForChange(change);
    const next = reanchorAnnotation(
      entry.annotation,
      change,
      $editedPlainText || $editedContent || '',
      target
    );
    updateAnnotation(entry.annotation.id, next);
    setSelectedChange(change.id);
    selectedAnnotationId = next.id;
    editorRef?.scrollToChange?.(change.id);
  }

  /** @param {Event & { currentTarget: HTMLTextAreaElement }} event */
  function handleNotesChange(event) {
    updateGeneralNotes(event.currentTarget.value);
  }

  /** @param {{ changeId: string, rationale: string }} data */
  function handlePopoverSave(data) {
    const { changeId, rationale } = data;
    setSelectedChange(changeId);
    const existing = popoverAnnotationId
      ? $annotationEntries.find((entry) => entry.annotation.id === popoverAnnotationId) || null
      : null;
    const change = $visibleChanges.find((entry) => entry.id === changeId) || null;
    const target =
      (popoverTargetId && $reviewTargets.find((entry) => entry.id === popoverTargetId)) ||
      (change ? ensureTargetForChange(change) : null);

    saveAnnotationForTarget({ existing, change, target, rationale });
    clearPopoverState();
  }

  /** @param {{ changeId: string }} data */
  function handlePopoverRemove(data) {
    const entry =
      (popoverAnnotationId &&
        $annotationEntries.find((item) => item.annotation.id === popoverAnnotationId)) ||
      $annotationEntries.find(
        (item) => item.status === 'active' && item.change?.id === data.changeId
      );
    if (entry) {
      removeAnnotation(entry.annotation.id);
      if (selectedAnnotationId === entry.annotation.id) {
        selectedAnnotationId = null;
      }
    }
    clearPopoverState();
  }

</script>

<svelte:window onkeydown={handleKeydown} />

{#if !tauriAvailable}
  <div class="web-fallback">
    <div class="web-fallback-inner">
      <h1>Marginalia runs as a Mac app</h1>
      <p>This review screen needs the desktop app's file access. The homepage has the overview and install steps.</p>
      <div class="web-fallback-actions">
        <a class="btn btn-primary" href="/">Homepage</a>
        <a class="btn" href="https://github.com/samay58/marginalia" target="_blank" rel="noreferrer">GitHub</a>
      </div>
    </div>
  </div>
{:else}
  <div class="app" inert={helpOpen || !!recoveryCandidate}>
    <TopBar
      title={titleParts.name}
      folder={titleParts.folder}
      mode={viewMode}
      {railOpen}
      rationaleOpen={effectiveRationaleOpen}
      compact={compactLayout}
      {finishing}
      onModeChange={setViewMode}
      onToggleRail={() => (railOpen = !railOpen)}
      onToggleRationale={() => (rationaleOpen = !rationaleOpen)}
      onHelp={() => (helpOpen = true)}
      onDone={handleDone}
    />

    {#if errorNotice && !recoveryCandidate}
      <div class="notice error" role="alert">
        <span>{errorNotice}</span>
        <button type="button" class="btn icon-btn" aria-label="Dismiss error" onclick={() => (errorNotice = '')}>
          <svg width="12" height="12" viewBox="0 0 12 12" aria-hidden="true"><path d="M2.5 2.5l7 7m0-7l-7 7" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" /></svg>
        </button>
      </div>
    {/if}

    {#if degradedMode && !recoveryCandidate}
      <p class="notice" role="status">Some highlights are unavailable. Editing, rationales and the bundle still work.</p>
    {/if}

    <main class="desk">
      {#if showRail}
        <ChangeRail
          bind:this={changeRailRef}
          changes={$substantiveChanges}
          groups={railGroups}
          trivialChanges={$trivialChanges}
          trivialCount={$trivialChangeCount}
          annotationChangeIds={$annotatedChangeIds}
          annotationTargetIds={$annotatedTargetIds}
          annotationCount={$annotationEntries.length}
          selectedChangeId={$selectedChangeId}
          selectedTargetId={$selectedTargetId}
          onSelectChange={(change, x, y) => selectChange(change, { x, y, openPopover: compactLayout })}
          onSelectGroup={handleRailGroupSelect}
          onJumpToEditor={() => editorRef?.focus?.()}
        />
      {/if}

      <div class="editor-column">
        <Editor
          bind:this={editorRef}
          initialContent={$editedContent}
          diffResult={$diffResult}
          annotationEntries={$annotationEntries}
          annotatedChangeIds={$annotatedChangeIds}
          selectedAnnotationId={selectedAnnotationId}
          selectedChangeId={$selectedChangeId}
          onChange={handleContentChange}
          onPlainTextChange={updatePlainText}
          onInitialRender={handleInitialRender}
          onLineChange={(line) => currentLine.set(line)}
          getDiffResult={() => $diffResult}
          onClickChange={handleEditorChangeClick}
          onSelectAnchor={handleAnchorSelect}
          onRuntimeError={enterDegradedMode}
        />
      </div>

      {#if showRationale}
        <AnnotationColumn
          bind:this={annotationColumnRef}
          onClose={() => (rationaleOpen = false)}
          selectedChange={$selectedChange}
          selectedTarget={$selectedTarget}
          selectedAnnotationEntry={selectedAnnotationEntry}
          annotationEntries={$annotationEntries}
          hasEdits={editCount > 0}
          isComposing={composerOpen}
          isReattaching={!!reattachingAnnotationId}
          composerDraft={composerDraft}
          onSelectChange={(change) => selectChange(change, { openPopover: compactLayout })}
          onSelectAnnotation={handleAnnotationListSelect}
          onStartCompose={handleStartCompose}
          onDraftInput={handleComposeDraftInput}
          onSaveCompose={handleSaveCompose}
          onCancelCompose={() => closeComposer({ returnFocus: true })}
          onRemoveSelected={handleRemoveSelected}
          onStartReattach={handleStartReattach}
          onCancelReattach={() => (reattachingAnnotationId = null)}
        />
      {/if}
    </main>

    <SessionDrawer
      open={notesExpanded}
      generalNotes={$generalNotes}
      onNotesInput={handleNotesChange}
      onClose={() => (notesExpanded = false)}
    />

    <StatusBar
      edits={editCount}
      rationales={$annotationEntries.length}
      {saveState}
      onShortcut={handleShortcut}
    />
  </div>

  {#if referenceDrawerOpen}
    <div class="scrim drawer-scrim" role="presentation" onclick={() => (referenceDrawerOpen = false)}></div>
    <div class="reference-drawer">
      <ReferencePane
        {referenceFiles}
        {activeReferenceIndex}
        onSelectIndex={(index) => (activeReferenceIndex = index)}
        onPickReferenceFile={pickReferenceFile}
        onClose={() => (referenceDrawerOpen = false)}
      />
    </div>
  {/if}

  <AnnotationPopover
    changeId={popoverChangeId}
    text={popoverText}
    draft={popoverDraft}
    x={popoverX}
    y={popoverY}
    visible={popoverVisible && compactLayout}
    canRemove={!!popoverAnnotationId}
    onDraftInput={(value) => (popoverDraft = value)}
    onSave={handlePopoverSave}
    onRemove={handlePopoverRemove}
    onClose={clearPopoverState}
  />

  <HelpSheet open={helpOpen} onClose={() => (helpOpen = false)} />

  {#if recoveryCandidate}
    <div class="scrim modal-scrim"></div>
    <div class="recovery" role="alertdialog" aria-modal="true" aria-labelledby="recovery-title" aria-describedby="recovery-copy">
      <h2 id="recovery-title">Resume your last review?</h2>
      <p id="recovery-copy">A review was still open when Marginalia last closed. Resume picks up your edits and rationales where you left them.</p>
      <dl>
        <dt>File</dt>
        <dd>{recoveryCandidate.filePath || 'Unknown file'}</dd>
        <dt>Last saved</dt>
        <dd>{recoveryCandidate.updatedAt ? new Date(recoveryCandidate.updatedAt).toLocaleString() : 'Unknown'}</dd>
      </dl>
      <div class="recovery-actions">
        <button type="button" class="btn btn-danger" onclick={discardRecoveredSession}>Discard</button>
        <button type="button" class="btn btn-primary" onclick={resumeRecoveredSession}>Resume</button>
      </div>
    </div>
  {/if}
{/if}

<style>
  .app {
    display: flex;
    flex-direction: column;
    height: 100vh;
    height: 100dvh;
    min-height: 0;
    background: var(--canvas);
  }

  .notice {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-3);
    padding: var(--space-2) var(--space-3) var(--space-2) var(--space-5);
    border-bottom: 1px solid var(--rule);
    font-size: var(--text-sm);
    color: var(--ink-2);
  }

  .notice.error {
    color: var(--danger);
    background: var(--danger-soft);
  }

  .desk {
    display: flex;
    flex: 1;
    min-height: 0;
  }

  .editor-column {
    display: flex;
    flex: 1;
    min-width: 0;
    min-height: 0;
  }

  .scrim {
    position: fixed;
    inset: 0;
    background: var(--scrim);
    animation: fade var(--dur-fast) var(--ease);
  }

  .drawer-scrim {
    z-index: var(--z-drawer);
  }

  .modal-scrim {
    z-index: var(--z-modal);
  }

  .reference-drawer {
    position: fixed;
    top: var(--topbar-h);
    right: 0;
    bottom: var(--bottombar-h);
    width: min(480px, 44vw);
    background: var(--sheet-bg);
    -webkit-backdrop-filter: blur(24px) saturate(1.5);
    backdrop-filter: blur(24px) saturate(1.5);
    border-left: 1px solid var(--rule);
    box-shadow: var(--shadow-pop);
    z-index: calc(var(--z-drawer) + 1);
    animation: slide-in 220ms var(--ease-drawer);
  }

  @keyframes fade {
    from {
      opacity: 0;
    }
  }

  @keyframes slide-in {
    from {
      transform: translateX(20px);
      opacity: 0;
    }
  }

  @keyframes modal-in {
    from {
      opacity: 0;
      transform: translate(-50%, -50%) scale(0.97);
    }
  }

  .recovery {
    position: fixed;
    top: 50%;
    left: 50%;
    transform: translate(-50%, -50%);
    width: min(460px, calc(100vw - 48px));
    padding: var(--space-6);
    border-radius: var(--radius-lg);
    background: var(--sheet-bg);
    -webkit-backdrop-filter: blur(28px) saturate(1.5);
    backdrop-filter: blur(28px) saturate(1.5);
    box-shadow:
      inset 0 1px 0 var(--glass-specular),
      var(--shadow-pop);
    z-index: calc(var(--z-modal) + 1);
    animation: modal-in var(--dur) var(--ease);
  }

  .recovery h2 {
    font-size: var(--text-md);
    font-weight: 600;
    text-wrap: balance;
  }

  .recovery p {
    margin-top: var(--space-2);
    font-size: var(--text-sm);
    color: var(--ink-2);
  }

  .recovery dl {
    display: grid;
    grid-template-columns: auto 1fr;
    gap: var(--space-1) var(--space-4);
    margin-top: var(--space-4);
    font-size: var(--text-sm);
  }

  .recovery dt {
    color: var(--ink-3);
  }

  .recovery dd {
    color: var(--ink);
    overflow-wrap: anywhere;
  }

  .recovery-actions {
    display: flex;
    justify-content: flex-end;
    gap: var(--space-2);
    margin-top: var(--space-6);
  }

  .web-fallback {
    display: grid;
    place-items: center;
    min-height: 100vh;
    padding: var(--space-6);
  }

  .web-fallback-inner {
    max-width: 30rem;
  }

  .web-fallback h1 {
    font-size: 24px;
    font-weight: 600;
    letter-spacing: -0.02em;
    text-wrap: balance;
  }

  .web-fallback p {
    margin-top: var(--space-2);
    color: var(--ink-2);
  }

  .web-fallback-actions {
    display: flex;
    gap: var(--space-2);
    margin-top: var(--space-5);
  }
</style>
