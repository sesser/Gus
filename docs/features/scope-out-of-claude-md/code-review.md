# Scope out of CLAUDE.md: code review

Owner: code-reviewer. Date: 2026-11-30. Step 4 of `docs/WORKFLOW.md` (docs and process change: reviewed because it touches `.claude/agents/` and `docs/WORKFLOW.md`).
Reviewed: `docs/scope-out-of-claude-md`, develop..4ae6cc0 (one commit). Build and tests: not run, by instruction; nothing in `Sources/`, `Tests/`, `Scripts/` or `Package.swift` reads `CLAUDE.md`'s content (see Checked and fine).

## Verdict
Ready for the pull request. The move is faithful and every instruction that named the CLAUDE.md sections now names `docs/SCOPE.md`. One small gap (C1: the product manager's read list) is worth fixing in the same PR; the rest are nits.

## Findings
| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C1 | Should fix | `.claude/agents/product-manager.md:15` | The read list ("`CLAUDE.md`, `README.md`, `docs/roadmap.md`, and the folders under `docs/features/`") does not include `docs/SCOPE.md`. The same sentence says the point is to learn "what already exists". Until now `CLAUDE.md` gave it that; after this branch it no longer does. | A product manager started on a new feature (or a triage) reads the list as written and never opens `docs/SCOPE.md`, so it specifies against a picture of the app that lacks every shipped feature's limits and rulings, and the Not yet list. It only meets the file at Ship (line 32), which is too late for a PRD. Nothing in `CLAUDE.md`'s pointer reaches it either: the pointer is in `CLAUDE.md`, which it does read, but its own ordered list is what it follows. | Prompt consistency |
| C2 | Nit | `docs/features/_inventory.md:190`, `:228` | Source cells say "CL Scope" (abbreviation defined at line 103 as `CLAUDE.md`). That section is now `docs/SCOPE.md`. | A reader following the citation finds only the short pointer. The file is the product manager's and describes itself as a reference, so the fix is one edit at the next Ship or reconcile. | Ownership: inventory is the product manager's |
| C3 | Nit | `.claude/agents/swift-macos-engineer.md:32`, `.claude/agents/apple-ui-designer.md:76`, `.claude/agents/code-reviewer.md:13` | These prompts say to read `CLAUDE.md` (and the engineer "any architecture notes") but none points to `docs/SCOPE.md`. Their only route to it is the `## Scope` pointer at the end of a 474-line `CLAUDE.md`. | An engineer or designer changing an area with recorded limits may not open the entry. This is the intended cost of the change (the owner's goal is to stop loading it), and the pointer says to read the entry for the area; so this is a judgement for the owner, not a defect. Consider a one-clause mention in the engineer's and designer's step "read the spec" if misses show up. | None |
| C4 | Nit | `CLAUDE.md:469-474` | The pointer says "It is not loaded into sessions". True for the file's own text, but a reader may take it to mean sessions never read it. Also `## Scope` sits after Architecture rules, last in the file, where a long file's tail is easiest to skip. | Cosmetic. | None |

## Questions
None for the designer or product manager.

## Checked and fine
- Moved text: re-checked by diffing `develop:CLAUDE.md` from `## Scope so far` to the end (blank lines ignored) against `docs/SCOPE.md` from the same heading. The only difference is the added `## Not yet` heading before "Not yet: publishing to Apple Photos…". No other text lost or changed.
- `docs/SCOPE.md` contains no reference to `CLAUDE.md` other than its own header line (which records the move); its internal cross-references ("see the #161 entry", "Library launch guard entry") are within the file and still resolve. The 474 lines left in `CLAUDE.md` have no reference to an entry that moved (grep for "entry", "below", "Scope", "Not yet").
- `CLAUDE.md`: Layout lists `docs/SCOPE.md` (line 265); the agent table's product-manager row names `docs/SCOPE.md` and no longer `CLAUDE.md`; the `## Scope` pointer exists.
- `.claude/agents/product-manager.md`: Ship step (line 32) and Roadmap rules (line 93, "These describe the product as it is", was "Those three", correctly reworded now that the list is `README.md`, the inventory and `SCOPE.md`; line 100 reconcile check) all name `docs/SCOPE.md`. "Never edit `CLAUDE.md`; propose changes in your report" is consistent with the Ownership table. No other agent prompt (code-reviewer, qa-tester, engineer, designer) mentions "Scope so far" or "Not yet"; their `CLAUDE.md` references are to the rules, the debug-script paragraph and the commands, which stayed.
- `docs/WORKFLOW.md`: Ship (line 35), "Another PR shipped first" (line 39), Bug fixes (line 43) name `docs/SCOPE.md`. Ownership table: `docs/SCOPE.md` product-manager, updated at Ship, read-only for others; `CLAUDE.md` owner, agents propose. The conflict rule reads consistently: the product manager only writes `SCOPE.md`, so "the owner's other edits to the README" is the right remaining carve-out, and `CLAUDE.md` is correctly dropped from it (the owner's edits to `CLAUDE.md` are no longer in the set of conflicting product-manager edits). Remaining `CLAUDE.md` mentions in WORKFLOW (code-reviewer checklist, risk areas, debug-script in Build, "Rules" text) are about rules, not the sections.
- `.claude/settings.json`, `README.md` (no mention of the sections), `docs/roadmap.md` (line 133 is a dated Dropped-table note about "CLAUDE.md 'Not yet'", historical; line 26 is about principles), `.github/` (no `CLAUDE` references; `detect-code-changes` treats `docs/` and `*.md` as docs-only, so `docs/SCOPE.md` stays docs-only and CI behaves as before), `Scripts/`: no stale references.
- Tests: `grep CLAUDE Tests Scripts Package.swift` matches only doc comments in `DemosaicKernelTests`, `MergeSafetyTests`, `ColorNoiseReductionTests` (and a worktree copy, ignored). The tests that read repository files read `README.md`, `THIRD_PARTY_NOTICES.md` and `docs/USER_GUIDE.md` through `RepositoryFiles.url`; none read `CLAUDE.md` or `docs/SCOPE.md`. `BrandingTests` and `LocalizationTests` scan sources, not these files, so they cannot break.
- Left alone on purpose and fine: `docs/features/*` and `docs/archive/*` mentions, source comments citing `CLAUDE.md` sections that remain ("Checking image code", FAT32 image, RAW+JPEG, toolbar scroll view).
- Not part of this change but noticed: `.claude/worktrees/pr-after-signoff-79cedc/` holds an old full checkout with the old text; it is not tracked here and was not reviewed.

## Follow-up
Second pass, 2026-11-30: commit 32059d2 only (docs-only; no build or tests, by instruction).

| # | Disposition | Commit |
|---|-------------|--------|
| C1 | Fixed. `.claude/agents/product-manager.md:15` now reads `CLAUDE.md`, `README.md`, `docs/SCOPE.md` (with a one-clause description), `docs/roadmap.md`, then the feature folders. It sits before the roadmap, so a PRD is written against the shipped picture. | 32059d2 |
| C2 | Not fixed, accepted: `_inventory.md` is the product manager's file, and its "CL Scope" source cells (lines 190, 228) get corrected at the next Ship or reconcile. Nothing reads them mechanically. | deferred |
| C3 | Not fixed, accepted as the intended cost: the `CLAUDE.md` `## Scope` pointer is the other agents' route to the file. Revisit with a clause in the engineer's and designer's prompts only if misses show up. | none |
| C4 | Fixed. The pointer now says "It is not loaded automatically: open it and read the entry for the area you are working in before changing that area." Placement at the end of the file is unchanged (nit, left). | 32059d2 |

The commit touches only `.claude/agents/product-manager.md`, `CLAUDE.md` (the pointer) and this file. No new findings.
