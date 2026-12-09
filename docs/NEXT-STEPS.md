# Next steps

Working list. Not an issue tracker; prune when done.

## Blind side-by-side review as a first-class use case (2026-07-20)

Used Marginalia today to run a blind model comparison for Cold Start: a generated `side-by-side.md` with anonymized outputs (A/B/C/D per group), reviewed inline, feedback captured through the normal bundle flow. It worked well and forced actually reading the material instead of skimming a report table.

Friction found in this use case:
- Feedback requires deleting something before the rationale box is usable. For read-and-judge documents (nothing to edit), pre-inserted deletable placeholder lines after each item are the workaround. A native "comment without edit" annotation would remove the workaround entirely.
- Long multi-group documents overwhelm a single session. Chunking into rounds by hand works; a per-section review mode (or a "resume at section N" affordance) would do it natively.

Candidate follow-ups, in rough order of value:
1. Annotation without deletion (comment-only anchors).
2. Section-aware review sessions for long documents.
3. A documented recipe for the blind-comparison workflow (generator conventions: group headers, anonymized labels, answer key kept outside the reviewed file).
