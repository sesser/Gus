import Foundation
import GRDB
@testable import PhotoApp
@testable import PhotoCore
import PhotoFixtures
import Testing

/// What the Publish sheet saves goes through the window's write chain (issue
/// #401, part 5): in the order it was changed, and a failed save is said. The
/// server is a `FakeImmichServer`.
@MainActor
@Suite("Publish choices are saved in order, and a failure is said", .timeLimit(.minutes(2)))
struct PublishWriteTests {
    @MainActor struct Fixture {
        let library: ScratchLibrary
        let publish: PublishModel
        let server: FakeImmichServer
        let service: RemoteServiceRecord
        let serviceID: Int64

        func settings() async throws -> RemotePublishSettings {
            try await library.catalog.publishSettings(serviceID: serviceID)
        }

        func presetNames() async throws -> [String] {
            try await library.catalog.exportPresets().map(\.name)
        }

        /// Refuses `event` ("INSERT", "UPDATE", "DELETE") on `table`, and
        /// nothing else: a run's own records are saved meanwhile.
        func refuse(_ event: String, on table: String) async throws {
            try await library.catalog.database.write { db in
                try db.execute(sql: """
                    CREATE TRIGGER refuse\(event) BEFORE \(event) ON \(table)
                    BEGIN SELECT RAISE(ABORT, 'refused by the test'); END
                    """)
            }
        }

        /// The failed save's one Activity row.
        func expectWarning(_ body: () async throws -> Void) async throws {
            let model = library.model
            let restores = model.failedSaveRestores
            try await body()
            await waitUntil { model.failedSaveRestores > restores }
            let warnings = model.activity.messages.filter { $0.title == ActivityTitle.saveChanges }
            #expect(warnings.count == 1)
            #expect(warnings.first?.isWarning == true)
            #expect(warnings.first?.text.hasPrefix(SaveFailureText.notSaved(count: 1) + "\n") == true)
        }
    }

    static let mapA = [PublishFolderMapping(volumeIdentity: "V", folderPath: "A", lastKnownPath: "/A", serverPath: "/srv/a")]
    static let mapB = [PublishFolderMapping(volumeIdentity: "V", folderPath: "B", lastKnownPath: "/B", serverPath: "/srv/b")]

    /// The Publish sheet open on one photo, its server checked.
    private func withSheet(_ body: (Fixture) async throws -> Void) async throws {
        let server = try await FakeImmichServer()
        server.setPermissions(["all"])
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            let service = try await library.catalog.saveRemoteService(
                RemoteServiceRecord(name: "Home", address: server.address, allowsUnencrypted: true))
            try model.remoteKeyStore.setKey(FakeImmichServer.validKey, account: service.uuid)
            let publish = PublishModel(defaults: MemoryDefaults(), photoLibrary: nil)
            publish.library = model
            model.setFocus(0)
            publish.begin()
            await waitUntil { if case .passed = publish.check { !publish.isLoading && publish.names.count == 1 } else { false } }
            try await body(Fixture(library: library, publish: publish, server: server, service: service,
                                   serviceID: try #require(service.id)))
        }
    }

    /// Turns enough for a write beside the chain to get there first.
    private func turns(_ fixture: Fixture) async throws {
        for _ in 0..<30 {
            await Task.yield()
            _ = try await fixture.presetNames()
        }
    }

    private func saveMap(_ map: [PublishFolderMapping], _ publish: PublishModel) {
        publish.showFolderMapPage()
        publish.editingMap = map
        publish.closeFolderMapPage(saving: true)
    }

    // MARK: Folder map

    @Test func folderMapsAreSavedInOrder() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            saveMap(Self.mapA, publish)
            saveMap(Self.mapB, publish)
            // Shown at once, saved in its turn.
            #expect(publish.folderMap == Self.mapB)
            try await turns(fixture)
            #expect(try await fixture.settings().folderMap.isEmpty)
            // Choosing the server again reads the map only once it is saved.
            let choosing = Task { await publish.choose(fixture.service) }
            try await turns(fixture)
            #expect(publish.folderMap == Self.mapB)
            gate.open()
            await choosing.value
            await fixture.library.settle()
            #expect(try await fixture.settings().folderMap == Self.mapB)
            #expect(publish.folderMap == Self.mapB)
        }
    }

    @Test func aFolderMapThatIsNotSavedGoesBack() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            saveMap(Self.mapA, publish)
            await fixture.library.settle()
            try await pollSaved { try await fixture.settings().folderMap == Self.mapA }
            try await fixture.refuse("INSERT", on: "remotePublishSettings")
            try await fixture.expectWarning { saveMap(Self.mapB, publish) }
            await waitUntil { publish.folderMap == Self.mapA }
            #expect(try await fixture.settings().folderMap == Self.mapA)
        }
    }

    /// Without the chain a save lands in its own time.
    private func pollSaved(_ saved: () async throws -> Bool) async throws {
        while try await !saved() {
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    // MARK: Choices and the album a run made

    /// Publishes to a new album "Trip"; the run has ended.
    private func publishToNewAlbum(_ publish: PublishModel) async throws -> PublishRun {
        await waitUntil { publish.albumsState == .loaded }
        publish.album = .new(name: "Trip")
        publish.newAlbumName = "Trip"
        #expect(await publish.confirm())
        await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
        let run = try #require(publish.runs.last)
        #expect(run.ending == .completed && run.counts.published == 1)
        return run
    }

    /// The run goes on beside a held write; its choices, then its album, are
    /// saved after that write.
    @Test func choicesThenTheMadeAlbumAreSavedInOrder() async throws {
        try await withSheet { fixture throws in
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            fixture.publish.visibility = .archive
            _ = try await publishToNewAlbum(fixture.publish)
            try await turns(fixture)
            #expect(try await fixture.settings().choices == nil)
            gate.open()
            await fixture.library.settle()
            let saved = try #require(try await fixture.settings().choices)
            #expect(saved.visibility == .archive)
            guard case .existing(_, "Trip") = saved.album else {
                Issue.record("The made album is not remembered: \(saved.album)")
                return
            }
        }
    }

    @Test func choicesThatAreNotSavedAreSaidAndTheRunGoesOn() async throws {
        try await withSheet { fixture throws in
            try await fixture.refuse("INSERT", on: "remotePublishSettings")
            try await fixture.expectWarning {
                #expect(await fixture.publish.confirm())
                let publish = fixture.publish
                await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
                #expect(publish.runs.last?.ending == .completed)
                #expect(publish.runs.last?.counts.published == 1)
            }
            #expect(try await fixture.settings().choices == nil)
        }
    }

    @Test func aMadeAlbumThatIsNotRememberedIsSaid() async throws {
        try await withSheet { fixture throws in
            // The run's choices are an insert, its album an update.
            try await fixture.refuse("UPDATE", on: "remotePublishSettings")
            try await fixture.expectWarning { _ = try await publishToNewAlbum(fixture.publish) }
            let saved = try #require(try await fixture.settings().choices)
            #expect(saved.album == .none)
        }
    }

    // MARK: Export presets

    /// Two saves of one new name in a row are one preset, with the later settings.
    @Test func presetsAreSavedInOrder() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            publish.editor.settings.jpegQuality = 0.5
            publish.savePreset(named: "Web")
            publish.editor.settings.jpegQuality = 0.7
            publish.savePreset(named: "web")
            try await turns(fixture)
            #expect(try await fixture.presetNames().isEmpty)
            gate.open()
            await fixture.library.settle()
            let saved = try await fixture.library.catalog.exportPresets()
            #expect(saved.map(\.name) == ["Web"])
            #expect(saved.first?.settings.jpegQuality == 0.7)
            await waitUntil { publish.presets.count == 1 && publish.presetID == saved.first?.id }
            #expect(publish.modifiedPreset == nil)
        }
    }

    @Test func aDeletedPresetWaitsItsTurn() async throws {
        try await withPreset { fixture throws in
            let publish = fixture.publish
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            publish.deleteSelectedPreset()
            try await turns(fixture)
            #expect(try await fixture.presetNames() == ["Web"])
            gate.open()
            await fixture.library.settle()
            #expect(try await fixture.presetNames().isEmpty)
            await waitUntil { publish.presets.isEmpty && publish.presetID == nil }
        }
    }

    @Test func aPresetThatIsNotSavedIsSaid() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            publish.editor.settings.jpegQuality = 0.5
            try await fixture.refuse("INSERT", on: "exportPreset")
            try await fixture.expectWarning { publish.savePreset(named: "Web") }
            #expect(publish.presets.isEmpty && publish.presetID == nil)
            // The form keeps what was typed.
            #expect(publish.editor.settings.jpegQuality == 0.5)
        }
    }

    @Test func aPresetThatIsNotDeletedStaysSelected() async throws {
        try await withPreset { fixture throws in
            let publish = fixture.publish
            let id = publish.presetID
            try await fixture.refuse("DELETE", on: "exportPreset")
            try await fixture.expectWarning { publish.deleteSelectedPreset() }
            #expect(publish.presets.map(\.name) == ["Web"] && publish.presetID == id)
        }
    }

    /// A preset picked while a save waits for its turn stays picked (code
    /// review C16): Update would write its settings into the saved one.
    @Test func aPresetPickedDuringASaveStaysPicked() async throws {
        try await withPreset { fixture throws in
            let publish = fixture.publish
            let web = publish.presetID
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            publish.editor.settings.jpegQuality = 0.3
            publish.savePreset(named: "Print")
            publish.applyPreset(id: web)
            gate.open()
            await fixture.library.settle()
            await waitUntil { publish.presets.count == 2 }
            #expect(publish.presetID == web)
            #expect(publish.modifiedPreset == nil)
        }
    }

    /// Of two presets saved in a row, the later one is selected.
    @Test func theLastPresetSavedIsSelected() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            publish.savePreset(named: "One")
            publish.savePreset(named: "Two")
            await fixture.library.settle()
            await waitUntil { publish.presets.count == 2 }
            #expect(publish.presets.first { $0.id == publish.presetID }?.name == "Two")
        }
    }

    // MARK: The form while saved choices are read

    /// A second server, "Away", with its own saved map and choices, listed.
    private func addServer(_ fixture: Fixture) async throws -> (server: FakeImmichServer, service: RemoteServiceRecord) {
        let server = try await FakeImmichServer()
        server.setPermissions(["all"])
        let catalog = fixture.library.catalog
        let service = try await catalog.saveRemoteService(
            RemoteServiceRecord(name: "Away", address: server.address, allowsUnencrypted: true))
        try fixture.library.model.remoteKeyStore.setKey(FakeImmichServer.validKey, account: service.uuid)
        let id = try #require(service.id)
        try await catalog.saveFolderMap(Self.mapB, serviceID: id)
        try await catalog.savePublishChoices(PublishChoices(settings: ExportSettings(), album: .none, visibility: .archive,
                                                            stacking: false), serviceID: id)
        await fixture.publish.loadServers()
        return (server, service)
    }

    /// The sheet opened again while an earlier change is still being saved:
    /// the form is off until the saved choices are in it, so none can be made
    /// and then replaced, and Publish stays off (code review C14).
    @Test func theFormIsOffUntilTheSavedChoicesAreIn() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            #expect(!publish.formIsOff && publish.canPublish)
            fixture.library.model.showsPublishSheet = false
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            publish.begin()
            for _ in 0..<30 {
                #expect(publish.formIsOff && !publish.canPublish)
                try await turns(fixture)
            }
            gate.open()
            await waitUntil { publish.canPublish }
            #expect(!publish.formIsOff && publish.serviceID == fixture.serviceID)
        }
    }

    /// The same for a server picked in the open sheet.
    @Test func theFormIsOffWhileAServerIsChosen() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let away = try await addServer(fixture)
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            let choosing = Task { await publish.choose(away.service) }
            try await turns(fixture)
            #expect(publish.formIsOff && !publish.canPublish)
            gate.open()
            await choosing.value
            #expect(!publish.formIsOff && publish.visibility == .archive)
        }
    }

    /// The opening's own choice of server never replaces a later one.
    @Test func theOpeningDoesNotReplaceAServerChosenMeanwhile() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            // "Away" is first by name: the opening's own choice.
            _ = try await addServer(fixture)
            let catalog = fixture.library.catalog
            try await catalog.saveFolderMap(Self.mapA, serviceID: fixture.serviceID)
            try await catalog.savePublishChoices(PublishChoices(settings: ExportSettings(), album: .none, visibility: .archive,
                                                                stacking: false), serviceID: fixture.serviceID)
            fixture.library.model.showsPublishSheet = false
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            publish.begin()
            let choosing = Task { await publish.choose(fixture.service) }
            try await turns(fixture)
            gate.open()
            await choosing.value
            await waitUntil { publish.canPublish }
            try await turns(fixture)
            #expect(publish.serviceID == fixture.serviceID && publish.visibility == .archive)
            #expect(publish.folderMap == Self.mapA)
        }
    }

    /// A saved server that changes while the sheet opens doesn't decide which
    /// server it opens on: the one of the last opening isn't chosen again.
    @Test func aServerChangeDuringTheOpeningChoosesNothing() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let away = try await addServer(fixture)
            fixture.library.model.showsPublishSheet = false
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            publish.begin()
            var changed = fixture.service
            changed.address = changed.address.replacingOccurrences(of: "127.0.0.1", with: "localhost")
            _ = try await fixture.library.catalog.saveRemoteService(changed)
            publish.serversChanged()
            await waitUntil { publish.servers.contains { $0.address == changed.address } }
            try await turns(fixture)
            gate.open()
            await waitUntil { publish.canPublish }
            // The first by name, as at any opening with none remembered.
            #expect(publish.serviceID == away.service.id && publish.folderMap == Self.mapB)
        }
    }

    /// Choosing a server twice around another: the first load, landing late,
    /// is not the one the form shows as done.
    @Test func onlyTheNewestLoadTurnsTheFormOn() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let away = try await addServer(fixture)
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            let loads = [away.service, fixture.service, away.service].map { service in
                Task { await publish.choose(service) }
            }
            // The chosen server's connection changed meanwhile: checked again
            // with the form as it is, which holds nothing of this server yet.
            try await turns(fixture)
            let recheck = Task { await publish.choose(away.service, keepingChoices: true) }
            try await turns(fixture)
            #expect(publish.formIsOff)
            gate.open()
            for load in loads { await load.value }
            await recheck.value
            #expect(!publish.formIsOff && publish.serviceID == away.service.id)
            #expect(publish.visibility == .archive && !publish.stacking)
            #expect(publish.folderMap == Self.mapB)
        }
    }

    /// The folder map can't be opened, or saved, for a server whose map isn't
    /// loaded: the previous server's would be saved over it (code review C15).
    @Test func aFolderMapIsNeverSavedOverAnotherServers() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let away = try await addServer(fixture)
            let id = try #require(away.service.id)
            saveMap(Self.mapA, publish)
            await fixture.library.settle()
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            let choosing = Task { await publish.choose(away.service) }
            try await turns(fixture)
            #expect(!publish.canEditFolderMap)
            #expect(publish.folderMap != Self.mapA)
            publish.showFolderMapPage()
            #expect(publish.page == .main)
            gate.open()
            await choosing.value
            publish.closeFolderMapPage(saving: true)
            await fixture.library.settle()
            #expect(try await fixture.library.catalog.publishSettings(serviceID: id).folderMap == Self.mapB)
            #expect(try await fixture.settings().folderMap == Self.mapA)
            // Loaded: its own map opens.
            #expect(publish.canEditFolderMap)
            publish.showFolderMapPage()
            #expect(publish.page == .folderMap && publish.editingMap == Self.mapB)
        }
    }

    /// A map that can't be read is not an empty one: it can't be edited, so
    /// it is never saved over.
    @Test func aFolderMapThatIsNotReadCannotBeEdited() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            try fixture.library.catalog.database.write { db in
                try db.execute(sql: "ALTER TABLE remotePublishSettings RENAME TO moved")
            }
            await publish.choose(fixture.service)
            #expect(!publish.formIsOff && !publish.canEditFolderMap)
            publish.showFolderMapPage()
            #expect(publish.page == .main)
        }
    }

    private func holdMainThread() { Thread.sleep(forTimeInterval: 0.05) }

    /// Settings read while a folder map is kept are read again: the older map
    /// never replaces it (code review C22).
    @Test func aFolderMapKeptDuringAReadStays() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            for _ in 0..<5 {
                saveMap(Self.mapA, publish)
                await fixture.library.settle()
                publish.showFolderMapPage()
                publish.editingMap = Self.mapB
                let choosing = Task { await publish.choose(fixture.service, keepingChoices: true) }
                await waitUntil { publish.isLoading }
                // The read ends while the main thread is busy; Done comes before it lands.
                holdMainThread()
                publish.closeFolderMapPage(saving: true)
                await choosing.value
                await fixture.library.settle()
                #expect(publish.folderMap == Self.mapB)
                #expect(try await fixture.settings().folderMap == Self.mapB)
            }
        }
    }

    // MARK: What runs is what was shown at the press (code review C19)

    /// Maps the photo's own folder to `serverPath`.
    private func map(to serverPath: String, _ publish: PublishModel) throws -> [PublishFolderMapping] {
        let file = try #require(publish.sources.values.first?.files.first)
        return [PublishFolderMapping(volumeIdentity: file.volumeIdentity,
                                     folderPath: (file.relativePath as NSString).deletingLastPathComponent,
                                     lastKnownPath: "/A", serverPath: serverPath)]
    }

    private func searches(_ server: FakeImmichServer) -> [String] {
        server.requests.filter { $0.path == "/api/search/metadata" }
            .map { String(decoding: $0.body, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/") }
    }

    /// The map shown is still being saved at the press, and isn't: nothing is
    /// published with the one before it.
    @Test func aMapThatIsNotSavedGivesThePublishUp() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let mapA = try map(to: "/srv/a", publish), mapB = try map(to: "/srv/b", publish)
            saveMap(mapA, publish)
            await fixture.library.settle()
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            try await fixture.refuse("INSERT", on: "remotePublishSettings")
            saveMap(mapB, publish)
            #expect(publish.canPublish)
            fixture.server.add(.holdCheck)
            let publishing = Task { await publish.confirm() }
            try await turns(fixture)
            #expect(publish.isConfirming)
            try await fixture.expectWarning { gate.open() }
            await waitUntil { publish.folderMap == mapA }
            fixture.server.clearFaults()
            fixture.server.releaseHeldChecks()
            #expect(await publishing.value == false)
            await waitUntil { !publish.isPublishing }
            #expect(publish.runs.isEmpty && fixture.server.uploads.isEmpty && searches(fixture.server).isEmpty)
            #expect(publish.startIssue == PublishText.folderMapNotSaved)
            // Given up, not stuck: pressed again it runs with the map shown.
            await waitUntil { publish.canPublish }
            #expect(await publish.confirm())
            await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
            #expect(searches(fixture.server).contains { $0.contains("/srv/a") })
            #expect(!searches(fixture.server).contains { $0.contains("/srv/b") })
        }
    }

    /// The reason goes when another destination is chosen, and isn't given
    /// for a Publish that was cancelled (design D16).
    @Test func aMapThatIsNotSavedIsSaidOnlyWhereItApplies() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let away = try await addServer(fixture)
            @MainActor func pressWithAFailingSave(cancelling: Bool) async throws {
                let gate = Gate()
                defer { gate.open() }
                fixture.library.model.persist { await gate.wait() }
                saveMap(Self.mapA, publish)
                let publishing = Task { await publish.confirm() }
                await waitUntil { publish.isConfirming }
                if cancelling { publish.sheetClosed() }
                gate.open()
                #expect(await publishing.value == false)
                await fixture.library.settle()
            }
            try await fixture.refuse("INSERT", on: "remotePublishSettings")
            try await pressWithAFailingSave(cancelling: false)
            #expect(publish.startIssue == PublishText.folderMapNotSaved)
            await publish.choose(away.service)
            #expect(publish.startIssue == nil)
            await publish.choose(fixture.service)
            await waitUntil { publish.canPublish }
            try await pressWithAFailingSave(cancelling: true)
            #expect(publish.startIssue == nil && publish.runs.isEmpty)
        }
    }

    /// The same with the Skip or New Copy question to come: it isn't asked
    /// over a map that may not be saved.
    @Test func aMapThatIsNotSavedAsksNothing() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let mapA = try map(to: "/srv/a", publish), mapB = try map(to: "/srv/b", publish)
            saveMap(mapA, publish)
            #expect(await publish.confirm())
            await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
            await fixture.library.settle()
            publish.begin()
            await waitUntil { publish.canPublish }
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            try await fixture.refuse("INSERT", on: "remotePublishSettings")
            saveMap(mapB, publish)
            let publishing = Task { await publish.confirm() }
            for _ in 0..<10 where publish.question == nil { try await turns(fixture) }
            #expect(publish.question == nil && publish.isConfirming)
            try await fixture.expectWarning { gate.open() }
            await waitUntil { publish.folderMap == mapA }
            #expect(await publishing.value == false)
            if publish.question != nil { publish.answer(skip: false) }
            await waitUntil { !publish.isConfirming && !publish.isPublishing }
            #expect(publish.question == nil && publish.runs.count == 1)
        }
    }

    /// Between a failed save and reading what is saved, the map shown is
    /// neither: Publish waits. A map kept on a page opened meanwhile is saved.
    @Test func aMapThatIsNotSavedIsUnknownUntilRead() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let model = fixture.library.model
            let first = Gate(), second = Gate()
            defer { first.open(); second.open() }
            model.persist { await first.wait() }
            try await fixture.refuse("INSERT", on: "remotePublishSettings")
            saveMap(Self.mapA, publish)
            publish.showFolderMapPage()
            publish.editingMap = Self.mapB
            // Holds the read that puts the map back.
            model.persist { await second.wait() }
            first.open()
            await pollUntil { model.isRestoringAfterFailedSave }
            #expect(!publish.folderMapIsLoaded && !publish.canPublish && !publish.canCheckOriginals)
            try fixture.library.catalog.database.write { db in try db.execute(sql: "DROP TRIGGER refuseINSERT") }
            publish.closeFolderMapPage(saving: true)
            #expect(publish.folderMapIsLoaded && publish.canPublish)
            second.open()
            await fixture.library.settle()
            #expect(try await fixture.settings().folderMap == Self.mapB)
            #expect(publish.folderMap == Self.mapB)
        }
    }

    /// A map saved in time runs, though its save was pending at the press.
    @Test func aMapSavedDuringThePressIsUsed() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let mapB = try map(to: "/srv/b", publish)
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            saveMap(mapB, publish)
            let publishing = Task { await publish.confirm() }
            try await turns(fixture)
            #expect(publish.isConfirming && publish.runs.isEmpty)
            gate.open()
            #expect(await publishing.value)
            await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
            #expect(searches(fixture.server).contains { $0.contains("/srv/b") })
            #expect(try await fixture.settings().folderMap == mapB)
        }
    }

    private func fillForm(_ publish: PublishModel) {
        publish.visibility = .archive
        publish.stacking = false
        publish.album = .none
        publish.editor.settings.metadata = .none
        publish.description = "Mine"
    }

    /// Changes what the form shows, as a late change would.
    private func changeForm(_ publish: PublishModel) {
        publish.visibility = .timeline
        publish.stacking = true
        publish.album = .new(name: "Other")
        publish.newAlbumName = "Other"
        publish.editor.settings.metadata = .all
        publish.description = "Other"
    }

    private func expectPressed(_ run: PublishRun?) throws {
        let run = try #require(run)
        #expect(run.choices.visibility == .archive && !run.choices.stacking && run.choices.album == .none)
        #expect(run.choices.settings.metadata == .none && run.description == "Mine")
    }

    /// Whatever changes in the form after the press, during the check or while
    /// the question is up, the run has the values shown at the press.
    @Test func theRunHasTheValuesOfThePress() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            fillForm(publish)
            fixture.server.add(.holdCheck)
            let publishing = Task { await publish.confirm() }
            await waitUntil { publish.isConfirming }
            await pollUntil { fixture.server.requests.filter { $0.path == "/api/server/version" }.count == 2 }
            changeForm(publish)
            fixture.server.clearFaults()
            fixture.server.releaseHeldChecks()
            #expect(await publishing.value)
            await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
            try expectPressed(publish.runs.last)

            await fixture.library.settle()
            publish.begin()
            await waitUntil { publish.canPublish }
            fillForm(publish)
            #expect(await publish.confirm() == false)
            #expect(publish.question != nil)
            changeForm(publish)
            publish.answer(skip: false)
            await waitUntil { publish.runs.count == 2 && !publish.isPublishing && publish.runs.last?.ending != nil }
            try expectPressed(publish.runs.last)
        }
    }

    // MARK: The destination is the press's too (code review C23)

    /// A pick in Destination and a press right after or before it, in either
    /// order of their turns: nothing goes anywhere, and no server's saved
    /// choices change. Then a press for the server shown goes to that one.
    @Test(arguments: [true, false])
    func aServerPickedAtThePressGetsNothing(pickedFirst: Bool) async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let away = try await addServer(fixture)
            let id = try #require(away.service.id)
            let catalog = fixture.library.catalog
            let awayChoices = try await catalog.publishSettings(serviceID: id).choices
            publish.stacking = false
            await pickAndPress(publish, pickedFirst: pickedFirst) { await publish.choose(away.service) }
            await fixture.library.settle()
            #expect(publish.runs.isEmpty && fixture.server.uploads.isEmpty && away.server.uploads.isEmpty)
            #expect(try await fixture.settings().choices == nil)
            #expect(try await catalog.publishSettings(serviceID: id).choices == awayChoices)

            await waitUntil { publish.canPublish }
            #expect(await publish.confirm())
            await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
            #expect(fixture.server.uploads.isEmpty && away.server.uploads.count == 1)
            #expect(publish.runs.last?.choices.visibility == .archive)
        }
    }

    /// The same between a server and Apple Photos.
    @Test(arguments: [true, false], [true, false])
    func applePhotosPickedAtThePressGetsNothing(toPhotos: Bool, pickedFirst: Bool) async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let photos = FakePhotoLibrary()
            publish.photoLibrary = photos
            if !toPhotos { await publish.choosePhotoLibrary() }
            #expect(publish.canPublish)
            await pickAndPress(publish, pickedFirst: pickedFirst) {
                if toPhotos { await publish.choosePhotoLibrary() } else { await publish.choose(fixture.service) }
            }
            await fixture.library.settle()
            #expect(publish.runs.isEmpty && fixture.server.uploads.isEmpty && photos.adds.isEmpty)
            #expect(try await fixture.settings().choices == nil)

            await waitUntil { publish.canPublish }
            #expect(await publish.confirm())
            await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
            #expect(photos.adds.count == (toPhotos ? 1 : 0) && fixture.server.uploads.count == (toPhotos ? 0 : 1))
        }
    }

    /// Both are the person's, one event after the other, and each has a task:
    /// what is pressed is what is shown, before the pick has had its turn.
    private func pickAndPress(_ publish: PublishModel, pickedFirst: Bool, pick: @escaping @MainActor () async -> Void) async {
        let early = pickedFirst ? Task { await pick() } : nil
        let pressed = publish.press()
        #expect(pressed != nil && pressed?.server?.id == publish.serviceID)
        let publishing = Task { if let pressed { await publish.confirm(pressed) } else { false } }
        let late = pickedFirst ? nil : Task { await pick() }
        #expect(await publishing.value == false)
        await early?.value
        await late?.value
    }

    // MARK: Saved settings that can't be read (code review C20, design D12)

    private func rename(_ from: String, to: String, _ fixture: Fixture) throws {
        try fixture.library.catalog.database.write { db in try db.execute(sql: "ALTER TABLE \(from) RENAME TO \(to)") }
    }

    /// One failed read, then a working catalog: with stacking on nothing is
    /// published or searched for without the map, until Try Again has read it.
    @Test func anUnreadMapIsNotPublishedWithAsEmpty() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let catalog = fixture.library.catalog
            try await catalog.saveFolderMap(Self.mapA, serviceID: fixture.serviceID)
            try await catalog.savePublishChoices(PublishChoices(settings: ExportSettings(), album: .none, visibility: .archive,
                                                                stacking: true), serviceID: fixture.serviceID)
            try rename("remotePublishSettings", to: "moved", fixture)
            await publish.choose(fixture.service)
            try rename("moved", to: "remotePublishSettings", fixture)
            await waitUntil { if case .passed = publish.check { true } else { false } }
            #expect(publish.savedSettingsUnread && !publish.folderMapIsLoaded)
            #expect(publish.stacking && !publish.canPublish && !publish.canCheckOriginals)
            #expect(await publish.confirm() == false)
            #expect(publish.runs.isEmpty)
            // Without stacking the map isn't needed; the line stays, and what
            // is stored isn't replaced by choices that were never read.
            publish.stacking = false
            #expect(publish.canPublish && publish.savedSettingsUnread)
            #expect(await publish.confirm())
            await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
            await fixture.library.settle()
            #expect(try await fixture.settings().choices?.visibility == .archive)
            #expect(try await fixture.settings().choices?.stacking == true)
        }
    }

    @Test func tryAgainReadsTheSavedSettings() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let catalog = fixture.library.catalog
            try await catalog.saveFolderMap(Self.mapA, serviceID: fixture.serviceID)
            try await catalog.savePublishChoices(PublishChoices(settings: ExportSettings(), album: .none, visibility: .archive,
                                                                stacking: true), serviceID: fixture.serviceID)
            try rename("remotePublishSettings", to: "moved", fixture)
            await publish.choose(fixture.service)
            await publish.readSavedSettingsAgain()
            #expect(publish.savedSettingsUnread)
            try rename("moved", to: "remotePublishSettings", fixture)
            await publish.readSavedSettingsAgain()
            #expect(!publish.savedSettingsUnread && publish.folderMapIsLoaded)
            #expect(publish.folderMap == Self.mapA && publish.visibility == .archive)
            await waitUntil { publish.canPublish && publish.canCheckOriginals }
        }
    }

    /// The person's choices after a failed read stay, with the line, when
    /// Try Again fails too and when the server changes in the import window;
    /// a Try Again that works loads the saved ones (code review C24).
    @Test func onlyATryAgainThatWorksReplacesTheChoices() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let catalog = fixture.library.catalog
            try await catalog.savePublishChoices(PublishChoices(settings: ExportSettings(), album: .none, visibility: .timeline,
                                                                stacking: true), serviceID: fixture.serviceID)
            try rename("remotePublishSettings", to: "moved", fixture)
            await publish.choose(fixture.service)
            fillForm(publish)
            @MainActor func expectTheirs() {
                #expect(publish.visibility == .archive && !publish.stacking && publish.savedSettingsUnread)
                #expect(publish.editor.settings.metadata == .none && publish.description == "Mine")
            }
            await publish.readSavedSettingsAgain()
            expectTheirs()
            try rename("moved", to: "remotePublishSettings", fixture)

            var changed = fixture.service
            changed.address = changed.address.replacingOccurrences(of: "127.0.0.1", with: "localhost")
            _ = try await catalog.saveRemoteService(changed)
            publish.serversChanged()
            await waitUntil { publish.service?.address == changed.address && publish.canPublish }
            expectTheirs()

            await publish.readSavedSettingsAgain()
            #expect(!publish.savedSettingsUnread && publish.visibility == .timeline && publish.stacking)
        }
    }

    /// An album made by a run over unread settings doesn't replace the
    /// remembered one (code review C27).
    @Test func aRunOverUnreadSettingsRemembersNoAlbum() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let saved = PublishChoices(settings: ExportSettings(), album: .existing(id: "saved", name: "Saved"),
                                       visibility: .archive, stacking: true)
            try await fixture.library.catalog.savePublishChoices(saved, serviceID: fixture.serviceID)
            try rename("remotePublishSettings", to: "moved", fixture)
            await publish.choose(fixture.service)
            try rename("moved", to: "remotePublishSettings", fixture)
            publish.stacking = false
            _ = try await publishToNewAlbum(publish)
            await fixture.library.settle()
            #expect(try await fixture.settings().choices == saved)
        }
    }

    /// Stored text that isn't a map, or isn't choices, is not an empty map or
    /// a server never published to, and stays as it is.
    @Test(arguments: ["folderMap", "choices"])
    func damagedSettingsAreNotReadAsNone(column: String) async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let catalog = fixture.library.catalog
            try await catalog.saveFolderMap(Self.mapA, serviceID: fixture.serviceID)
            let damaged = "[{\"volume"
            try catalog.database.write { db in
                try db.execute(sql: "UPDATE remotePublishSettings SET \(column) = ?", arguments: [damaged])
            }
            await publish.choose(fixture.service)
            await waitUntil { if case .passed = publish.check { true } else { false } }
            #expect(publish.savedSettingsUnread && !publish.canPublish && !publish.canEditFolderMap)
            publish.showFolderMapPage()
            publish.closeFolderMapPage(saving: true)
            publish.stacking = false
            #expect(await publish.confirm())
            await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
            await fixture.library.settle()
            let stored = try catalog.database.read { db in
                try String.fetchOne(db, sql: "SELECT \(column) FROM remotePublishSettings")
            }
            #expect(stored == damaged)
        }
    }

    /// A read that fails while the folder map page is open closes it, with
    /// the line in the sheet: no Done can drop the edit unsaid (C21).
    @Test func aFailedReadClosesTheFolderMapPage() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            saveMap(Self.mapA, publish)
            await fixture.library.settle()
            publish.visibility = .archive
            publish.showFolderMapPage()
            publish.editingMap = Self.mapB
            try rename("remotePublishSettings", to: "moved", fixture)
            await publish.choose(fixture.service, keepingChoices: true)
            #expect(publish.page == .main && publish.savedSettingsUnread)
            // The choices are the person's; only the map is unknown.
            #expect(publish.visibility == .archive)
            try rename("moved", to: "remotePublishSettings", fixture)
            await publish.readSavedSettingsAgain()
            #expect(!publish.savedSettingsUnread && publish.folderMap == Self.mapA && publish.visibility == .archive)
        }
    }

    // MARK: What the form shows while it loads (design D13, D14)

    /// A later opening shows nothing of the last one's server.
    @Test func aLaterOpeningForgetsTheLastServer() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            saveMap(Self.mapA, publish)
            await fixture.library.settle()
            publish.sheetClosed()
            publish.begin()
            #expect(publish.serviceID == nil && publish.folderMap.isEmpty && !publish.folderMapIsLoaded)
            await waitUntil { publish.canPublish }
            #expect(publish.serviceID == fixture.serviceID && publish.folderMap == Self.mapA)
        }
    }

    /// Checked again with the choices kept: the form stays on, Publish and
    /// Edit Folder Map… wait, and what is typed meanwhile stays.
    @Test func aLoadThatKeepsTheChoicesLeavesTheFormOn() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            let choosing = Task { await publish.choose(fixture.service, keepingChoices: true) }
            try await turns(fixture)
            #expect(!publish.formIsOff && !publish.canPublish && !publish.canEditFolderMap)
            publish.description = "Typed"
            publish.visibility = .archive
            gate.open()
            await choosing.value
            await waitUntil { publish.canPublish }
            #expect(publish.description == "Typed" && publish.visibility == .archive)
        }
    }

    // MARK: Retry Failed

    /// Stop on a Retry Failed that waits for a change to be saved ends it at
    /// once, with nothing sent (code review C17).
    @Test func stopEndsARetryThatWaits() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            fixture.server.add(.answer(method: "POST", path: "/assets", status: 413, times: 1))
            #expect(await publish.confirm())
            await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
            let failed = try #require(publish.runs.last)
            #expect(failed.counts.failed == 1 && publish.offersRetry(failed))
            let server = fixture.server
            func uploads() -> Int { server.requests.filter { $0.method == "POST" && $0.path == "/api/assets" }.count }
            func checks() -> Int { server.requests.filter { $0.path == "/api/server/version" }.count }
            let sent = uploads(), checked = checks()

            let gate = Gate()
            defer { gate.open() }
            fixture.library.model.persist { await gate.wait() }
            publish.retry(failed.id)
            await pollUntil { checks() > checked }
            // Past its check, at the wait.
            for _ in 0..<10 { try await turns(fixture) }
            #expect(publish.isPublishing)
            publish.cancel()
            // The chain is still held: only Stop can end it.
            await waitUntil { !publish.isPublishing }
            #expect(uploads() == sent)
            #expect(publish.runs.last?.ending == failed.ending && publish.runs.last?.endedAt == failed.endedAt)
        }
    }

    /// A run without stacking is retried without the folder map, so a damaged
    /// one doesn't matter (code review C26).
    @Test func aRetryWithoutStackingNeedsNoMap() async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            publish.stacking = false
            fixture.server.add(.answer(method: "POST", path: "/assets", status: 413, times: 1))
            #expect(await publish.confirm())
            await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
            await fixture.library.settle()
            let failed = try #require(publish.runs.last)
            #expect(failed.counts.failed == 1)
            try fixture.library.catalog.database.write { db in
                try db.execute(sql: "UPDATE remotePublishSettings SET folderMap = 'x'")
            }
            publish.retry(failed.id)
            await waitUntil { publish.isPublishing }
            await waitUntil { !publish.isPublishing }
            #expect(publish.runs.last?.counts.failed == 0 && publish.runs.last?.counts.published == 1)
        }
    }

    /// The sheet with one preset, "Web", selected.
    private func withPreset(_ body: (Fixture) async throws -> Void) async throws {
        try await withSheet { fixture throws in
            let publish = fixture.publish
            publish.savePreset(named: "Web")
            await waitUntil { publish.presets.count == 1 && publish.presetID != nil }
            await fixture.library.settle()
            try await body(fixture)
        }
    }
}
