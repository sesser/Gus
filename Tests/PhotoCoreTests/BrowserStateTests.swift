import Foundation
import Testing
@testable import PhotoCore

@Suite("Per-source filter and sort")
struct SourceViewSettingsTests {
    private func store() -> (SourceViewSettingsStore, UserDefaults) {
        let defaults = UserDefaults(suiteName: "SourceViewSettingsTests-\(UUID().uuidString)")!
        return (SourceViewSettingsStore(defaults: defaults), defaults)
    }

    @Test func eachSourceKeepsItsOwnSettings() {
        let (store, _) = store()
        let picks = SourceViewSettings(rating: .atLeast(Rating(clamping: 3)), flag: .picked, search: "sony",
                                       sort: LibrarySort(key: .rating, ascending: false))
        store.save(picks, for: "album:4")
        #expect(store.settings(for: "album:4") == picks)
        #expect(store.settings(for: "all") == SourceViewSettings())
    }

    @Test func survivesANewStoreOnTheSameDefaults() {
        let (store, defaults) = store()
        let settings = SourceViewSettings(rating: .unrated, flag: .notRejected, sort: LibrarySort(key: .fileName))
        store.save(settings, for: "keyword:9")
        #expect(SourceViewSettingsStore(defaults: defaults).settings(for: "keyword:9") == settings)
    }

    @Test func aSourceWithoutSettingsTakesTheDefaultSort() {
        let (store, _) = store()
        let sort = LibrarySort(key: .rating, ascending: false)
        #expect(store.settings(for: "project:2", defaultSort: sort) == SourceViewSettings(sort: sort))
    }

    @Test func defaultsAreNotStoredAndRemovedSourcesAreForgotten() {
        let (store, defaults) = store()
        store.save(SourceViewSettings(flag: .rejected), for: "album:1")
        store.save(SourceViewSettings(), for: "album:2")
        let data = defaults.data(forKey: "browser.sourceSettings") ?? Data()
        let saved = try? JSONDecoder().decode([String: SourceViewSettings].self, from: data)
        #expect(saved?.keys.sorted() == ["album:1"])
        store.remove("album:1")
        #expect(store.settings(for: "album:1") == SourceViewSettings())
    }

    @Test func everyRuleRoundTrips() throws {
        let rules: [LibraryFilter.RatingRule] = [.any, .unrated, .atLeast(Rating(clamping: 2)), .exactly(Rating(clamping: 5))]
        for rating in rules {
            for flag in LibraryFilter.FlagRule.allCases {
                let settings = SourceViewSettings(rating: rating, flag: flag, search: "a, b",
                                                  sort: LibrarySort(key: .fileName, ascending: false))
                let data = try JSONEncoder().encode(settings)
                #expect(try JSONDecoder().decode(SourceViewSettings.self, from: data) == settings)
            }
        }
    }
}

@Suite("Browser subtitle")
struct BrowserSubtitleTests {
    @Test func countsPhotosSelectionAndFilter() {
        #expect(BrowserSubtitle.grid(shown: 4623, total: 4623, selected: 1, isFiltered: false) == .photos(4623))
        #expect(BrowserSubtitle.grid(shown: 4623, total: 4623, selected: 12, isFiltered: false)
            == .selected(12, of: 4623, filtered: false))
        #expect(BrowserSubtitle.grid(shown: 87, total: 4623, selected: 1, isFiltered: true) == .filtered(87, of: 4623))
        #expect(BrowserSubtitle.grid(shown: 87, total: 4623, selected: 5, isFiltered: true)
            == .selected(5, of: 87, filtered: true))
    }

    @Test func aTotalNotYetCountedIsTheShownCount() {
        #expect(BrowserSubtitle.grid(shown: 87, total: nil, selected: 0, isFiltered: true) == .filtered(87, of: 87))
    }

    @Test func theLoupeNamesTheSourceAndTheFilter() {
        #expect(BrowserSubtitle.loupe(isFiltered: false) == .source(filtered: false))
        #expect(BrowserSubtitle.loupe(isFiltered: true) == .source(filtered: true))
    }
}

@Suite("Empty source states")
struct EmptySourceStateTests {
    private let kinds: [EmptySourceState.SourceKind] = [.album, .smartAlbum, .other]

    @Test func aSourceShowingPhotosHasNoEmptyState() {
        for kind in kinds {
            for filtered in [false, true] {
                #expect(EmptySourceState.resolve(shownCount: 3, libraryCount: 40, isFiltered: filtered, source: kind) == nil)
            }
        }
    }

    @Test func anEmptyLibraryIsNoPhotosYetWhateverTheSourceOrFilter() {
        for kind in kinds {
            for filtered in [false, true] {
                #expect(EmptySourceState.resolve(shownCount: 0, libraryCount: 0, isFiltered: filtered, source: kind)
                    == .emptyLibrary)
            }
        }
    }

    @Test func aFilterHidingEverythingIsNoPhotosMatchForEveryKind() {
        for kind in kinds {
            #expect(EmptySourceState.resolve(shownCount: 0, libraryCount: 40, isFiltered: true, source: kind) == .noMatches)
        }
    }

    @Test func anEmptyAlbumSaysHowToAddPhotos() {
        #expect(EmptySourceState.resolve(shownCount: 0, libraryCount: 40, isFiltered: false, source: .album)
            == .emptySource(.album))
    }

    @Test func anEmptySmartAlbumPointsAtItsRules() {
        #expect(EmptySourceState.resolve(shownCount: 0, libraryCount: 40, isFiltered: false, source: .smartAlbum)
            == .emptySource(.smartAlbum))
    }

    @Test func otherEmptySourcesGetTheTitleOnly() {
        #expect(EmptySourceState.resolve(shownCount: 0, libraryCount: 40, isFiltered: false, source: .other)
            == .emptySource(.other))
    }
}

@Suite("File ▸ Stop's job")
struct StoppableJobTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func nothingRunningIsNil() {
        #expect(StoppableJob.newest([:]) == nil)
    }

    @Test func aSingleJobIsTheOne() {
        for job in StoppableJob.allCases {
            #expect(StoppableJob.newest([job: start]) == job)
        }
    }

    @Test func theNewestStartWins() {
        #expect(StoppableJob.newest([.export: start, .addFolders: start.addingTimeInterval(5)]) == .addFolders)
        #expect(StoppableJob.newest([.export: start.addingTimeInterval(9), .addFolders: start.addingTimeInterval(5),
                                     .cardImport: start]) == .export)
        #expect(StoppableJob.newest([.cardImport: start.addingTimeInterval(1), .export: start]) == .cardImport)
    }

    @Test func equalStartsAreDecidedTheSameWayEveryTime() {
        let all = Dictionary(uniqueKeysWithValues: StoppableJob.allCases.map { ($0, start) })
        // The last of `allCases` (a publish, issue #28) wins a tie, then a merge (issue #150).
        #expect(StoppableJob.newest(all) == .publish)
        var withoutPublish = all
        withoutPublish[.publish] = nil
        #expect(StoppableJob.newest(withoutPublish) == .merge)
        var withoutMerge = withoutPublish
        withoutMerge[.merge] = nil
        #expect(StoppableJob.newest(withoutMerge) == .cardImport)
    }
}

@Suite("Activity")
struct ActivityLogTests {
    @Test func keepsRecentMessagesNewestLastAndCountsUnseen() {
        var log = ActivityLog(limit: 3)
        for text in ["a", "b", "c", "d"] { log.post(text) }
        #expect(log.messages.map(\.text) == ["b", "c", "d"])
        #expect(log.unseenCount == 3)
        log.setPopoverShown(true)
        log.setPopoverShown(false)
        #expect(log.unseenCount == 0)
        log.post("b")
        #expect(log.messages.map(\.text) == ["c", "d", "b"])
        #expect(log.unseenCount == 1)
    }

    @Test func remembersWhetherAnUnseenMessageIsAWarning() {
        var log = ActivityLog()
        log.post("Imported 3 look-up tables.")
        #expect(!log.unseenHasWarning)
        log.post("Could not save the change.", title: "Set Rating", isWarning: true)
        log.post("Merged “a” into “b”.")
        #expect(log.unseenHasWarning)
        #expect(log.messages.last?.title == nil)
        #expect(log.messages[1].title == "Set Rating")
        log.setPopoverShown(true)
        #expect(!log.unseenHasWarning)
    }

    /// Issue #327 (AC5, R4): opening reads every message and keeps every message,
    /// closing and reopening lists them again. This supersedes #56's "read when
    /// the popover closes" (the item no longer hides, so it is not the anchor's
    /// problem), and #56's showsItem.
    @Test func openingThePopoverReadsTheMessagesAndKeepsThem() {
        var log = ActivityLog()
        log.post("This entry can't be applied.", title: "Revert to Earlier Edit", isWarning: true)
        log.post("Imported: 4. Already in the library: 0.", title: "Add Folder “Trip”")
        #expect(log.unseenCount == 2)
        #expect(log.unseenHasWarning)

        log.setPopoverShown(true)
        #expect(log.isPopoverShown)
        #expect(log.unseenCount == 0)
        #expect(!log.unseenHasWarning)
        #expect(log.messages.count == 2)

        log.setPopoverShown(false)
        #expect(!log.isPopoverShown)
        #expect(log.unseenCount == 0)
        log.setPopoverShown(true)
        #expect(log.messages.map(\.text) == ["This entry can't be applied.", "Imported: 4. Already in the library: 0."])
    }

    @Test func aMessagePostedUnderAnOpenPopoverIsReadAtOnce() {
        var log = ActivityLog()
        log.setPopoverShown(true)
        log.post("Exported 3 photos.", title: "Export")
        log.post("Could not write 1 photo.", title: "Export", isWarning: true)
        #expect(log.unseenCount == 0)
        #expect(!log.unseenHasWarning)
        #expect(log.badge(jobsRunning: false) == .none)
        log.setPopoverShown(false)
        #expect(log.unseenCount == 0)
        #expect(log.messages.count == 2)
        // Closed again: the next one is unread.
        log.post("Done.")
        #expect(log.unseenCount == 1)
    }

    @Test func closingAPopoverThatIsNotOpenReadsNothing() {
        var log = ActivityLog()
        log.post("Exported 3 photos.")
        log.setPopoverShown(false)
        #expect(log.unseenCount == 1)
    }

    @Test func clearRemovesTheMessagesAndTheUnreadStateAndNothingElse() {
        var log = ActivityLog()
        log.post("a", isWarning: true)
        log.post("b")
        let before = log.messages.map(\.id)
        log.clear()
        #expect(log.messages.isEmpty)
        #expect(log.unseenCount == 0)
        #expect(!log.unseenHasWarning)
        #expect(log.badge(jobsRunning: false) == .none)
        // An open popover stays open (design §6.2), and ids are not reused.
        log.setPopoverShown(true, anchor: .window)
        log.clear()
        #expect(log.isPopoverShown)
        #expect(log.anchor == .window)
        log.post("a", isWarning: true)
        #expect(!before.contains(log.messages[0].id))
    }

    @Test func clearOnAnEmptyLogChangesNothing() {
        var log = ActivityLog()
        let empty = log
        log.clear()
        #expect(log == empty)
    }

    @Test func theToggleOpensOnTheAnchorAskedForAndClosesWhateverItIs() {
        var log = ActivityLog()
        log.togglePopover(opening: .window)
        #expect(log.isPopoverShown)
        #expect(log.anchor == .window)
        // Pressed again with the popover open: never a second one (AC8).
        log.togglePopover(opening: .item)
        #expect(!log.isPopoverShown)
        log.togglePopover(opening: .item)
        #expect(log.isPopoverShown)
        #expect(log.anchor == .item)
        // Opening on the other anchor while open is a no-op: one popover at a time.
        log.setPopoverShown(true, anchor: .window)
        #expect(log.anchor == .item)
    }

    @Test func theBadgeIsTheCountTheWarningOrNothing() {
        var log = ActivityLog()
        #expect(log.badge(jobsRunning: false) == .none)
        log.post("Imported 3 look-up tables.")
        log.post("Merged “a” into “b”.")
        #expect(log.badge(jobsRunning: false) == .count(2))
        log.post("Could not save the change.", isWarning: true)
        #expect(log.badge(jobsRunning: false) == .warning(unread: 3))
        // A running job shows in its place; the badge returns when it ends.
        #expect(log.badge(jobsRunning: true) == .none)
        #expect(log.badge(jobsRunning: false) == .warning(unread: 3))
        log.setPopoverShown(true)
        #expect(log.badge(jobsRunning: false) == .none)
    }

    /// AC7: 21 distinct messages keep 20; the same message twice is one row at the end.
    @Test func twentyOneDistinctMessagesKeepTwentyAndARepeatMovesToTheEnd() {
        var log = ActivityLog()
        for index in 0..<21 { log.post("message \(index)") }
        #expect(log.messages.count == 20)
        #expect(log.messages.first?.text == "message 1")
        #expect(log.messages.last?.text == "message 20")
        log.post("message 5")
        #expect(log.messages.count == 20)
        #expect(log.messages.filter { $0.text == "message 5" }.count == 1)
        #expect(log.messages.last?.text == "message 5")
        // All 20 were unread, and the repeat was one of them: still 20 unread.
        #expect(log.unseenCount == 20)
        #expect(log.badge(jobsRunning: false) == .count(20))
    }

    /// C1 of the code review: a repeat whose older copy was already unread is
    /// one unread message, not two; one whose copy was read becomes unread.
    @Test func aRepeatOfAnUnreadMessageIsCountedOnce() {
        var log = ActivityLog()
        log.post("x")
        log.setPopoverShown(true)
        log.setPopoverShown(false)
        #expect(log.unseenCount == 0)
        log.post("a")
        log.post("a")
        log.post("a")
        #expect(log.messages.map(\.text) == ["x", "a"])
        #expect(log.unseenCount == 1)
        #expect(log.badge(jobsRunning: false) == .count(1))
        // A repeat of the read one moves it to the end and makes it unread.
        log.post("x")
        #expect(log.messages.map(\.text) == ["a", "x"])
        #expect(log.unseenCount == 2)
        // And a repeat of an unread warning by a plain one leaves no warning unread.
        var warned = ActivityLog()
        warned.post("e", isWarning: true)
        warned.post("e")
        #expect(warned.unseenCount == 1)
        #expect(warned.badge(jobsRunning: false) == .count(1))
    }

    /// The unread count is the number of unread messages in every sequence of
    /// posts, opens, closes and clears: compared with a list that marks each
    /// message itself (a fixed pseudo-random sequence, no clock or shared state).
    @Test func theUnreadCountMatchesAnIndependentCountInEverySequence() {
        struct Row { var text: String; var warning: Bool; var unread: Bool }
        var seed: UInt64 = 0x2545F4914F6CDD1D
        func next(_ bound: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(bound))
        }
        for limit in [3, 20] {
            var log = ActivityLog(limit: limit)
            var rows: [Row] = []
            var open = false
            for step in 0..<400 {
                switch next(8) {
                case 0:
                    open.toggle()
                    log.setPopoverShown(open)
                    if open { for index in rows.indices { rows[index].unread = false } }
                case 1 where step % 5 == 0:
                    log.clear()
                    rows.removeAll()
                default:
                    let text = "m\(next(6))"
                    let warning = next(4) == 0
                    log.post(text, isWarning: warning)
                    rows.removeAll { $0.text == text }
                    rows.append(Row(text: text, warning: warning, unread: !open))
                    if rows.count > limit { rows.removeFirst(rows.count - limit) }
                }
                let unread = rows.filter(\.unread)
                #expect(log.messages.map(\.text) == rows.map(\.text), Comment(rawValue: "limit \(limit) step \(step)"))
                #expect(log.unseenCount == unread.count, Comment(rawValue: "limit \(limit) step \(step)"))
                #expect(log.unseenHasWarning == unread.contains { $0.warning }, Comment(rawValue: "limit \(limit) step \(step)"))
            }
        }
    }

    @Test func keepsTwentyByDefault() {
        var log = ActivityLog()
        for index in 0..<25 { log.post("\(index)") }
        #expect(log.messages.count == 20)
        #expect(log.messages.first?.text == "5")
    }

    @Test func backgroundJobsShowAfterADelay() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(ActivityLog.shows(background: false, startedAt: start, now: start))
        #expect(!ActivityLog.shows(background: true, startedAt: start, now: start.addingTimeInterval(4.9)))
        #expect(ActivityLog.shows(background: true, startedAt: start, now: start.addingTimeInterval(5)))
    }
}
