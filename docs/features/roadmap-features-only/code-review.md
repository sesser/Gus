# Roadmap: significant end-user features only: code review

Owner: code-reviewer. Date: 2026-11-30. Step 4 of `docs/WORKFLOW.md` (docs and process change, no issue, tier n/a).
Reviewed: `docs/roadmap-features-only`, `develop`..`e05e060`. Build and tests: not run (docs-only diff, as asked).

## Verdict
The new rule is stated correctly in the three places the commit edits, and `docs/roadmap.md` matches the owner's lists. It is not fully consistent yet: one sentence in WORKFLOW's Typical session still puts bug fixes on the roadmap (and still names `CLAUDE.md` as Ship's target), `CLAUDE.md`'s agent table still describes the roadmap as the order of every open issue, and the product-manager prompt's Spec mode and PRD template still assume every feature gets a roadmap entry. Fix C1 to C4 before the PR; the rest are nits.

## Findings
| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C1 | Should fix | `docs/WORKFLOW.md:112` (Typical session, bug fix paragraph) | "Run Ship if the fix is on the roadmap or changes what the README or `CLAUDE.md` says." The commit changed the same trigger in the **Bug fixes** paragraph (line 55 area: now "changes what the README or `docs/SCOPE.md` says") but not here. | A bug is never on the roadmap now, so the first clause is dead, and the second names `CLAUDE.md`, whose scope sections moved to `docs/SCOPE.md` (the product manager must never edit `CLAUDE.md`). The two paragraphs give the main session different triggers. | Consistency with the ruling and with the Bug fixes paragraph. |
| C2 | Should fix | `CLAUDE.md:160` (agent table, `product-manager` row) | "Keeps `docs/roadmap.md` (the order of open GitHub issues; every feature and bug is an issue first ...)". After the ruling the roadmap orders only significant end-user features, not all open issues. | A reader of `CLAUDE.md` concludes bugs are on the roadmap. `CLAUDE.md` belongs to the owner, so this is a proposed edit, e.g. "the order of the open significant features, each an issue first; bugs and smaller work live only as issues". | The task's check that `CLAUDE.md` does not contradict the rule. |
| C3 | Should fix | `.claude/agents/product-manager.md:23` (Spec mode) and `:59` (PRD header `Roadmap: Now \| Next \| Later`) | Spec mode says "update the roadmap entry" and the PRD template requires a `Roadmap:` value of Now, Next or Later. A feature the owner judges not significant (a refinement of a shipped feature, which still takes the feature flow with a PRD) has none. | The product manager must put a non-significant feature on the roadmap to fill the header and the step, which is the thing the new "Roadmap rules" paragraph forbids. | New rule in `product-manager.md:95` and `docs/WORKFLOW.md:14`. |
| C4 | Should fix | `docs/roadmap.md:62` (#151) | The item keeps a long design narrative: "Open for the PRD: approach (Core Image if it offers stitching, the Hugin libraries, or a stitcher of our own); GRDB is the only dependency (ask first) and Hugin is GPL (owner, 2026-11-11)". The roadmap rule is one line, "a few words of problem", and the commit's purpose was to cut narrative. | Every other item is one short line; this is the stale narrative the task asked to check for. The content belongs in the issue (it already is there; if not, move it there). | `product-manager.md:97` and `docs/WORKFLOW.md:14` ("no per-item narrative"). |
| C5 | Nit | `docs/WORKFLOW.md:3` (Issues intro) | "`docs/roadmap.md` only orders the open ones". Read with the previous sentence ("every feature and every bug is a GitHub issue") it still says the roadmap orders all open issues. | Mild misreading; the Roadmap bullet corrects it. Suggest "orders only the significant open features". | Consistency. |
| C6 | Nit | `docs/WORKFLOW.md:35` (step 6 Ship) | "The product manager takes the feature off the roadmap's lists". The product-manager prompt was changed to "if it is on it"; WORKFLOW was not. | A feature that was never on the roadmap has nothing to take off. | Consistency between the two files. |
| C7 | Nit | `.claude/agents/product-manager.md:100` (Roadmap rules), `:3` (description) | Line 100: "A feature that is In progress belongs in Now" is the old wording that WORKFLOW's Rules line (105) was narrowed from ("A roadmap feature In progress ..."). Line 3 (description) still says Ship updates "CLAUDE.md's scope sections"; that moved to `docs/SCOPE.md` in PR #322 (older, not this commit). | Small drift between prompt and WORKFLOW. | Consistency. |
| C8 | Nit | `docs/roadmap.md:55` | "Order set by the owner (2026-11-30: the first six, in this order)" above a list of seven (#107 is the seventh). | Unclear whether #107's position is set. Say "in this order" or name #107 as last by the owner's ruling. | Accuracy. |
| C9 | Nit | `README.md:303`, `docs/features/_inventory.md:16,143,162` | README: "Roadmap: what's planned, what shipped and what was dropped"; the roadmap has no Shipped list (only a link to closed issues; older than this commit). `_inventory.md` cites roadmap rows (`metadata-reader-status`, `photo-pasteboard`, "roadmap Shipped") that this commit removed from the roadmap (older rows were already gone from the Shipped list). | Pointers to roadmap entries that no longer exist. The product manager owns both files; fix at its next reconcile. | Stale references. |

## Questions
- To the owner (via main session): the lists in `docs/roadmap.md` drop every other item that was on `develop`'s Next and Later (#199, #110, #108, #104 and the whole bugs and tooling tail, #82 among them). Each of those issues still carries `on-roadmap`. The label must be removed from all of them (the main session's job; `docs/WORKFLOW.md` says the label follows the roadmap), and #220 (new on Later) needs it added. Confirm that is wanted; the list of issues to unlabel is the numbers in `git show develop:docs/roadmap.md` Next and Later less the thirteen kept.
- Should #107 (`in-app-help`) count as "significant end-user feature"? It is on the owner's list, so yes; noted only because the WORKFLOW example list (publishing, integrations, stacks, panoramas, a map, printing) does not suggest it.

## Checked and fine
- `docs/WORKFLOW.md` Labels, Roadmap, Follow-ups, Bug fixes (step 6 trigger) and Rules' Now line read correctly and agree with the ruling. The Bug fixes trigger ("changes what the README or `docs/SCOPE.md` says") still makes sense: a bug fix is never on the roadmap, and the previously stated reason to run Ship (roadmap row) is gone; the fix that skips Ship still takes the `develop` merge and full run, and the product manager reconciles later.
- The Roadmap bullet keeps the owner's decision rule ("the owner's call; the product manager proposes") and the `on-roadmap` follow-the-roadmap sentence.
- `product-manager.md` Roadmap rules paragraph (line 95) and Ship's first bullet ("if it is on it") are correct; the reconcile line (102) already reports merged work still `on-roadmap`.
- Other agent prompts: `swift-macos-engineer.md:74` ("do not edit the roadmap"; follow-ups as proposed issues), `apple-ui-designer.md:78`, `code-reviewer.md`, `qa-tester.md` say nothing that puts bugs, tooling or follow-ups on the roadmap. Spikes (WORKFLOW "Spikes") and the Issues bullets Type, Spikes, Closing say nothing that assumes `on-roadmap`.
- `docs/roadmap.md`: Next is #297, #298, #299, #85, #90, #151, #107 and Later is #220, #29, #91, #97, #100, #105, as the owner chose; Now says nothing is in it; Vision and principles, the Dropped table (five rows, unchanged) and the Shipped link are kept; the dated narrative under Now and Next is gone; the opening paragraph states the rule.
- `CLAUDE.md:264` (roadmap in the layout list) and `docs/SCOPE.md` do not contradict the rule; `README.md` has no text putting bugs on the roadmap beyond the nit in C9.
- No source, test, script or package change; no parser, subprocess, file-writing or network change.

## Follow-up
Second pass, 2026-11-30, commit `9b2c64c` only (docs-only, nothing built or run).

| # | Result | Commit |
|---|--------|--------|
| C1 | Fixed. Typical session now reads "Run Ship if the fix changes what the README or `docs/SCOPE.md` says", the same trigger as the Bug fixes paragraph. | 9b2c64c |
| C2 | Fixed. The `CLAUDE.md` agent row says the roadmap orders "the significant end-user features only", every feature and bug is an issue first, and bugs and smaller work stay issues only. | 9b2c64c |
| C3 | Fixed. Spec mode updates the roadmap entry "if the feature is on the roadmap (or propose adding it if you think it is significant)"; the PRD header allows `Not on the roadmap`. | 9b2c64c |
| C4 | Fixed. The #151 line is one line of problem. The design notes (approach, Hugin is GPL, GRDB only) are no longer on the roadmap; the main session says they remain in the issue's body or comments, which I did not check (no `gh` call). | 9b2c64c |
| C5 | Fixed. The Issues intro says the roadmap "only orders the open significant features". | 9b2c64c |
| C6 | Fixed. Ship: "takes the feature off the roadmap's lists if it is on them". | 9b2c64c |
| C7 | Fixed. The Now rule in the product-manager prompt is "A roadmap feature that is In progress belongs in Now ... Work not on the roadmap takes no slot", matching WORKFLOW's Rules line; the description names `docs/SCOPE.md`. | 9b2c64c |
| C8 | Fixed. The Next heading says "Order set by the owner (2026-11-30)." | 9b2c64c |
| C9 | Not fixed here, by design: `README.md` and `docs/features/_inventory.md` belong to the product manager, which fixes the stale roadmap references at its next reconcile. Nit, does not block the PR. | none |

New findings: none. One older nit, not worth a change: Ship's first bullet in `.claude/agents/product-manager.md:29` says "Now or Next" and omits Later.

Main-session action (from the first pass, answered by the owner): the kept list is final. After the merge, remove `on-roadmap` from every issue not on Next or Later and add it to #220.

Verdict: C1 to C8 fixed and the edited sentences read correctly; C9 is deferred to the product manager's reconcile. Ready for the pull request.
