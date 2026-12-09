<script>
  import CopyBlock from '$lib/site/CopyBlock.svelte';

  const loop = [
    {
      num: '01',
      title: 'Draft lands',
      body: 'An agent writes a long-form draft.md / *-draft.md or adds <!-- REVIEW -->.',
    },
    {
      num: '02',
      title: 'Window opens',
      body: 'Marginalia opens that single file with a change rail and margin column.',
    },
    {
      num: '03',
      title: 'Edit and explain',
      body: 'Revise prose directly. Press ⌘/ to explain the few edits that set a rule.',
    },
    {
      num: '04',
      title: 'Bundle returns',
      body: 'Press Esc. Marginalia writes the 7-file bundle and exits.',
    },
  ];

  const artifacts = [
    {
      name: 'summary_for_agent.md',
      desc: 'Primary input for the agent: session notes, explained edits with before/after quotes, and unexplained changes.',
      preview: `# Review of memo-draft.md

The user made 3 edits and explained 2. The review took 2 min.

Start from final.md, which is the user's version of the draft.

## Explained edits

1. Replaced, line 3
   Before: "kind of a rough draft"
   After: "the working draft"
   Why: Drop hedging. State the claim plainly.

## Files

- final.md: the user's version
- changes.patch: exact line diff from original.md`,
    },
    {
      name: 'original.md',
      desc: 'Exact markdown before your review started.',
      preview: `# Memo\n\nThis is kind of a rough draft of the Q4 rollout.\n`,
    },
    {
      name: 'final.md',
      desc: 'Exact markdown after your edits.',
      preview: `# Memo\n\nThis is the working draft of the Q4 rollout.\n`,
    },
    {
      name: 'changes.patch',
      desc: 'Machine-readable diff-match-patch hunk file from original.md to final.md.',
      preview: `@@ -1,15 +1,14 @@\n # Memo%0A%0AThis is \n-kind of a rough\n+the working\n  draft\n`,
    },
    {
      name: 'changes.json',
      desc: 'Plain-text diff with stable IDs, change groups, and structural markdown changes (format 3.1).',
      preview: `{
  "bundle_format_version": "3.1",
  "changes": [
    {
      "id": "c_ab12",
      "type": "deletion",
      "text": "kind of a rough",
      "location": { "line": 3, "col": 8 }
    }
  ]
}`,
    },
    {
      name: 'annotations.json',
      desc: 'Durable rationale records anchored to review targets, with explicit stale status when an edit moves away (schema 3.1).',
      preview: `{
  "schema_version": "3.1",
  "annotations": [
    {
      "id": "note_m8xy1a",
      "rationale": "Drop hedging. State the claim plainly.",
      "status": "active",
      "target": {
        "change_id": "c_ab12",
        "resolved_change_id": "c_ab12",
        "excerpt": "kind of a rough"
      }
    }
  ],
  "general_notes": "Lead with the ask."
}`,
    },
    {
      name: 'provenance.json',
      desc: 'SHA-256 hashes, byte counts, and engine versions for every other file in the bundle (schema 1.1).',
      preview: `{
  "schema_version": "1.1",
  "bundle": { "format_version": "3.1" },
  "artifacts": [
    { "file": "final.md", "sha256": "...", "bytes": 4821 },
    { "file": "summary_for_agent.md", "sha256": "...", "bytes": 913 }
  ]
}`,
    },
  ];

  const manualHookExample = `{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Write|Edit",
        "hooks": [
          {
            "type": "command",
            "command": "bash ~/.marginalia/hooks/post-write.sh",
            "timeout": 1800000
          }
        ]
      }
    ]
  }
}`;

  let activeArtifact = $state(0);
</script>

<svelte:head>
  <title>Marginalia — Inline review for agent drafts</title>
  <meta
    name="description"
    content="Marginalia is a disposable macOS review window for agent-written drafts: edit prose inline, attach short rationales, and return a structured bundle."
  />
  <meta property="og:title" content="Marginalia" />
  <meta
    property="og:description"
    content="Edit agent drafts inline on macOS, attach short rationales, and return a structured bundle."
  />
</svelte:head>

<div class="marg-site">
  <header class="site-nav">
    <div class="site-shell">
      <div class="site-nav-inner">
        <a class="brand" href="/">
          <img class="brand-mark" src="/logo.png" alt="" width="22" height="22" />
          <span>Marginalia</span>
        </a>
        <nav class="nav-links" aria-label="Primary">
          <a href="#loop">Workflow</a>
          <a href="#bundle">Bundle</a>
          <a href="#install">Install</a>
          <a href="https://github.com/samay58/marginalia" target="_blank" rel="noreferrer">GitHub</a>
        </nav>
      </div>
    </div>
  </header>

  <main class="site-main">
    <section class="hero">
      <div class="site-shell">
        <p class="hero-kicker">macOS · MIT · Local files only</p>
        <h1>Your edits are the instructions.</h1>
        <p class="lead">
          Marginalia opens when an agent writes a real draft, lets you edit prose inline and explain the changes that matter,
          then writes <code>summary_for_agent.md</code> and exits.
        </p>

        <div class="hero-snippets">
          <CopyBlock
            label="Install app, CLI, and Claude Code hook"
            hint="macOS · no Homebrew required"
            value="curl -fsSL https://raw.githubusercontent.com/samay58/marginalia/main/scripts/install.sh | bash -s -- --with-claude --global"
          />
          <CopyBlock
            label="Or open any markdown file directly"
            hint="CLI"
            value="marginalia open ./memo-draft.md"
          />
        </div>
      </div>
    </section>

    <section id="loop" class="section">
      <div class="site-shell">
        <h2 class="section-title">How a review runs</h2>
        <p class="section-subtitle">
          Editing is faster than describing edits in chat. Marginalia captures both the revised text and the brief reasons behind it.
        </p>

        <ol class="loop-list">
          {#each loop as step (step.num)}
            <li class="loop-step">
              <span class="step-num">{step.num}</span>
              <strong>{step.title}</strong>
              <p>{step.body}</p>
            </li>
          {/each}
        </ol>
      </div>
    </section>

    <section class="section">
      <div class="site-shell">
        <h2 class="section-title">Opens only when a draft deserves review</h2>
        <p class="section-subtitle">
          The hook is gated out of the box so small scratch files and post-review revisions never interrupt you.
        </p>

        <div class="split">
          <div class="panel">
            <h3>When the hook triggers</h3>
            <ul class="rules-list">
              <li><strong>Long-form drafts:</strong> a <code>Write</code> to <code>draft.md</code> or <code>*-draft.md</code> with 400+ words of prose (frontmatter, code blocks, and comments excluded).</li>
              <li><strong>Explicit opt-in:</strong> any markdown file containing <code>&lt;!-- REVIEW --&gt;</code>, or an <code>Edit</code> that newly inserts it.</li>
              <li><strong>Single-window queue:</strong> concurrent drafts wait in order instead of spawning overlapping windows.</li>
            </ul>
          </div>

          <div class="panel">
            <h3>When it stays out of the way</h3>
            <ul class="rules-list">
              <li><strong>Quick-dismiss auto-snooze:</strong> press <code>Esc</code> within 8 seconds without editing to pause automatic popups for 45 minutes (or run <code>marginalia snooze</code> / <code>wake</code>).</li>
              <li><strong>Applying feedback:</strong> routine <code>Edit</code> calls never respawn Marginalia, and a 30-minute per-file cooldown prevents loops.</li>
              <li><strong>Opt-out &amp; headless:</strong> skips <code>&lt;!-- NO-REVIEW --&gt;</code>, scratch/tmp/archive paths, SSH, CI, and subagents automatically.</li>
            </ul>
          </div>
        </div>
      </div>
    </section>

    <section id="bundle" class="section">
      <div class="site-shell">
        <h2 class="section-title">The 7-file bundle</h2>
        <p class="section-subtitle">
          Closing with <code>Esc</code> writes a timestamped folder under <code>~/.marginalia/bundles/</code>. Feed
          <code>summary_for_agent.md</code> back to the agent; the other files carry exact diffs, rationale metadata, and hashes.
        </p>

        <div class="bundle-grid">
          <div class="bundle-list" role="tablist" aria-label="Bundle files">
            {#each artifacts as item, i (item.name)}
              <button
                class="bundle-item"
                class:active={i === activeArtifact}
                type="button"
                role="tab"
                aria-selected={i === activeArtifact}
                onclick={() => (activeArtifact = i)}
              >
                {item.name}
              </button>
            {/each}
          </div>
          <div class="bundle-detail" role="tabpanel" aria-live="polite">
            <h3>{artifacts[activeArtifact].name}</h3>
            <p>{artifacts[activeArtifact].desc}</p>
            <pre class="bundle-preview"><code>{artifacts[activeArtifact].preview}</code></pre>
          </div>
        </div>
      </div>
    </section>

    <section id="install" class="section">
      <div class="site-shell">
        <h2 class="section-title">Install and verify</h2>
        <p class="section-subtitle">
          Installs <code>Marginalia.app</code> (falling back to <code>~/Applications</code> on non-admin Macs), places
          <code>marginalia</code> on your <code>PATH</code>, and wires the Claude Code hook.
        </p>

        <div class="split">
          <div class="panel">
            <h3>One-line install</h3>
            <div class="hero-snippets">
              <CopyBlock
                label="App + CLI + global hook"
                value="curl -fsSL https://raw.githubusercontent.com/samay58/marginalia/main/scripts/install.sh | bash -s -- --with-claude --global"
              />
              <CopyBlock
                label="Check setup"
                hint="Verifies app, hook, and settings"
                value="marginalia doctor"
              />
            </div>
          </div>

          <div class="panel">
            <h3>Sync or async hook</h3>
            <p>
              Sync blocks the agent until you close the window. Async lets the agent continue and delivers
              <code>summary_for_agent.md</code> when you finish.
            </p>
            <div class="hero-snippets">
              <CopyBlock label="Switch to async" value="marginalia init --global --async" />
            </div>
            <details>
              <summary>Manual Claude Code hook config</summary>
              <pre class="bundle-preview"><code>{manualHookExample}</code></pre>
            </details>
          </div>
        </div>
      </div>
    </section>
  </main>

  <footer class="site-footer">
    <div class="site-shell">
      <div class="footer-row">
        <span>Marginalia · MIT License</span>
        <div class="footer-links">
          <a href="https://github.com/samay58/marginalia" target="_blank" rel="noreferrer">GitHub</a>
          <a href="/review">Desktop UI</a>
        </div>
      </div>
    </div>
  </footer>
</div>
