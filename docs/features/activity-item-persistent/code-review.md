# Activity item that stays: code review

Owner: code-reviewer. Date: 2026-12-03. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/activity-item-persistent`, `0c2a2a7..7ba95d7`. Build and tests: `swift build` clean; `swift test --filter "ActivityLogTests|ActivityItemPersistenceTests|LocalizationTests|BrandingTests"` passed (25 tests); the engineer's full run (1796 tests, 241 suites, CI-toolchain build) is in `status.md` and was not repeated. I did not launch the app.

## Verdict
Nearly ready: one real bug in the unread count (C1), which a persistent log makes visible, and a test that would have caught it. Fix C1 and C2, then it can go to qa-tester. Everything else in the checklist holds.

## Findings
| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `Sources/PhotoCore/Browser/ActivityLog.swift:57-66` (`post`) | A repeated message removes its older copy but still adds 1 to `unseenCount`. The old `min(…, messages.count)` cap only hid this while the list held nothing but unread messages. Now that read messages stay, the cap no longer protects. | Post "x"; open and close the popover (x is read); post "a" three times. Probe run: `unseen 2, messages ["x","a"], badge count(2)`. The badge, the tooltip ("2 unread messages") and the accessibility value say 2, but only one message is unread. A repeated error with a read message above it inflates the count the same way. Fix: when the removed duplicate is itself unread (its index is among the last `unseenCount`), do not count it again. | PRD R3, R12 (count states the unread messages); R6 |
| C2 | Nit | `Tests/PhotoCoreTests/BrowserStateTests.swift`, `twentyOneDistinctMessagesKeepTwentyAndARepeatMovesToTheEnd` (last assert) | The unread assertion is `unseenCount <= messages.count`, which C1 satisfies. The test cannot fail on a wrong count. | Pin the value, and add the C1 sequence (read "x", post "a" twice → `.count(1)`). | Tests |
| C3 | Nit | `ActivityToolbarItem.swift:258` (`ActivityText.unread`) | The badge-to-tooltip and accessibility-value choice is a pure function that design §13 asked to test "if it can be reached". It lives in PhotoApp, which has no tests, so nothing checks it. `ActivityItemPersistenceTests` reads source text for it instead. | Swapping the two strings, or dropping the warning variant, passes every test. Moving it to PhotoCore (next to `Badge`) allows a real test. Optional. | Tests |
| C4 | Nit | `DebugScript.swift`, `activity post` | `activity post warning` (no text) satisfies `rest.count >= 2` and posts an empty message. | Debug script only; ignore or require a text after `warning`. | none |

## Questions
- For the designer (already `status.md`'s M3): `@FocusedValue(\.libraryMenu)` may not resolve while the popover is the key window, so ⌘0 may be dead with the popover up, not a toggle. The design allows this (§7 fallback, AC8 either way); the engineer could not check it because the owner has not allowed activated launches. It stays a person's check.

## Checked and fine
- `ActivityLog`: `setPopoverShown` is the one place that reads (on open; a post under an open popover is read at once). The no-op guards hold (open on another anchor while open, close while closed). `clear()` zeroes unread, keeps the open state and anchor, and does not reset `nextID`. `badge(jobsRunning:)` follows the design. The 20-message limit and the repeat-moves-to-end are unchanged except C1.
- Toggle and anchors: `togglePopover` never opens a second popover. The two `activityPopover` bindings are mutually exclusive (get compares the anchor; set only closes when its own anchor is current), so no state ends true with no popover. The window anchor sits beside the ⌘K one, with the same `allowsHitTesting(false)` container.
- Concurrency: `ActivityLog`, `Badge` and `Anchor` are plain Sendable values; `ActivityAnchorProbe` is `@MainActor` and is called only from main-actor `LibraryModel`; no new `@unchecked Sendable` or `nonisolated(unsafe)`; no decoding, file or database work added. `NSApp.keyWindow` is read in a view body (main actor).
- Menus: Window ▸ Activity reads `menu?.model` and `canShowActivity` from the `libraryMenu` focused value, with the context published by the window (CLAUDE.md, Menus). `canShowActivity` covers a sheet or alert, the preset sheet and review mode. The item is enabled with an empty log.
- AppKitScrollView: the message list uses it, not a SwiftUI `ScrollView`.
- Strings: `Activity`, `Clear` and the three new keys are in the catalog (plural `one` and `other` for both unread keys; comments present); `LocalizationTests` and `BrandingTests` pass; no product name in any new string.
- R10: `ActivityLog` has no encoding, file, defaults, Keychain or logging. The tooltip and value come from the badge count only; the popover shows the message text as before (it never carries the link, per #326). `print activity` prints only the newest message's text, which was already so. Nothing new is persisted.
- Debug script: `post`, `clear`, `toggle`, `window`, `badge` and `toolbar visible` change no photos, so no `changing` group is needed. `activity badge` and `activity snapshot` write a PNG only to the path given in a script. The header documents each command.
- Superseded rulings (#56 A1, A2) are recorded in `status.md`, and the two tests that pinned them were replaced, not loosened. No golden, no tolerance, no migration, no rendering change, no dependency.
- `docs/USER_GUIDE.md` uses the design's terms and avoids "popover".
- Determinism: the new tests are pure value tests with no timing, I/O or shared state, which is the structural argument. I made no run-count claim.

## Risk area
No. Nothing in `docs/WORKFLOW.md`'s list is touched (no migration, edit stack, rendering, masters, sidecars, parser, subprocess, file writing outside the library or network code; the log is a main-actor value). Routine fits. `/security-review` is not needed.

## Follow-up
(Second pass fills this in.)
