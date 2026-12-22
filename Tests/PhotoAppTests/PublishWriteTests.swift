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
            // Bounded, so the unfixed wait fails here and not at the time limit.
            for _ in 0..<20 where publish.isPublishing { try await turns(fixture) }
            #expect(!publish.isPublishing)
            #expect(uploads() == sent)
            #expect(publish.runs.last?.ending == failed.ending && publish.runs.last?.endedAt == failed.endedAt)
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
