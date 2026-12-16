import Foundation
@testable import PhotoApp
import PhotoCore
import PhotoFixtures
import Testing

/// Publishing to Apple Photos through `PublishModel`, the sheet's model:
/// opening it on the selection, Publish, the run and what it records, the
/// Skip or New Copy question, and access refused. Photos is
/// `FakePhotoLibrary`; the model's preferences are a suite of their own.
@MainActor
@Suite("Publish model with Apple Photos", .timeLimit(.minutes(10)))
struct PublishModelTests {
    @Test func aRunAddsEachPhotoAndRecordsItsResults() async throws {
        try await PublishFixture.with([.jpeg("A"), .jpeg("B")]) { fixture throws in
            let publish = fixture.publish
            let ids = try fixture.selectAll()
            try await fixture.openSheet()
            #expect(publish.canPublish)

            #expect(await publish.confirm())
            #expect(!fixture.library.model.showsPublishSheet)
            let run = try await fixture.waitForRunToEnd()

            #expect(run.ending == .completed)
            #expect(run.counts.published == 2)
            #expect(run.counts.failed == 0)
            #expect(fixture.photos.adds.count == 2)
            // Access was already granted: read, never asked for.
            #expect(fixture.photos.requests == 0)
            #expect(try await PhotoLibraryPublishing.publishedBefore(ids, catalog: fixture.library.catalog) == Set(ids))
            #expect(publish.endedRuns.map(\.id) == [run.id])
            // Remembered in the model's own preferences (here in memory): the
            // next opening starts on Apple Photos with these settings.
            #expect(fixture.defaults.string(forKey: PublishModel.lastServerKey) == PhotoLibraryPublishing.destinationID)
            #expect(fixture.defaults.string(forKey: PublishModel.photoLibraryChoicesKey) != nil)
        }
    }

    /// An add Photos refuses is counted as failed and not recorded; the
    /// other photo is published and recorded.
    @Test func aRefusedAddIsCountedAndNotRecorded() async throws {
        try await PublishFixture.with([.jpeg("A"), .jpeg("B")]) { fixture throws in
            let ids = try fixture.selectAll()
            fixture.photos.enqueue([.fail(.invalidFile(nil))])
            try await fixture.openSheet()
            #expect(await fixture.publish.confirm())
            let run = try await fixture.waitForRunToEnd()

            #expect(run.counts.published == 1)
            #expect(run.counts.failed == 1)
            let recorded = try await PhotoLibraryPublishing.publishedBefore(ids, catalog: fixture.library.catalog)
            #expect(recorded.count == 1)
            #expect(run.retryCandidates.count == 1)
            #expect(recorded.isDisjoint(with: run.retryCandidates))
        }
    }

    /// Publishing the same photos again asks Skip or New Copy; Skip starts a
    /// run that adds nothing and says it skipped them.
    @Test func publishingAgainAsksAndSkipAddsNothing() async throws {
        try await PublishFixture.with([.jpeg("A"), .jpeg("B")]) { fixture throws in
            let publish = fixture.publish
            try fixture.selectAll()
            try await fixture.openSheet()
            #expect(await publish.confirm())
            _ = try await fixture.waitForRunToEnd()

            try await fixture.openSheet()
            #expect(await publish.confirm() == false)
            let question = try #require(publish.question)
            #expect(question.isPhotoLibrary)
            #expect((question.published, question.total) == (2, 2))

            publish.answer(skip: true)
            await waitUntil { publish.runs.count == 2 }
            let second = try await fixture.waitForRunToEnd()
            #expect(second.counts.skipped == 2)
            #expect(second.counts.published == 0)
            #expect(fixture.photos.adds.count == 2)
        }
    }

    /// Access asked for at Publish and refused: nothing is rendered, added
    /// or recorded, and the sheet stays up with the refusal.
    @Test func refusedAccessPublishesNothing() async throws {
        try await PublishFixture.with([.jpeg("A")], access: .notDetermined) { fixture throws in
            let publish = fixture.publish
            let ids = try fixture.selectAll()
            fixture.photos.setRequestAnswer(.denied)
            try await fixture.openSheet()
            #expect(publish.photoAccess == .notDetermined)
            #expect(publish.canPublish)

            #expect(await publish.confirm() == false)
            #expect(fixture.photos.requests == 1)
            #expect(publish.photoAccess == .denied)
            #expect(!publish.canPublish)
            #expect(fixture.library.model.showsPublishSheet)
            #expect(publish.runs.isEmpty)
            #expect(fixture.photos.adds.isEmpty)
            #expect(try await PhotoLibraryPublishing.publishedBefore(ids, catalog: fixture.library.catalog).isEmpty)
        }
    }
}

/// A scratch library with a `PublishModel` of its own: Apple Photos is a
/// `FakePhotoLibrary`, and the model's preferences (the last destination,
/// Apple Photos' remembered settings) are in memory only (`MemoryDefaults`),
/// so no test sees another's and nothing is left on disk.
@MainActor
struct PublishFixture {
    let library: ScratchLibrary
    let photos: FakePhotoLibrary
    let publish: PublishModel
    let defaults: MemoryDefaults

    static func with(_ masters: [ScratchLibrary.Master], access: PhotoLibraryAccess = .authorized,
                     _ body: (PublishFixture) async throws -> Void) async throws {
        let defaults = MemoryDefaults()
        try await ScratchLibrary.with(masters) { library in
            let photos = FakePhotoLibrary(access: access)
            let publish = PublishModel(defaults: defaults, photoLibrary: photos)
            publish.library = library.model
            try await body(PublishFixture(library: library, photos: photos, publish: publish, defaults: defaults))
        }
    }

    /// Selects every listed photo; returns their versions.
    @discardableResult
    func selectAll() throws -> [Int64] {
        let model = library.model
        try #require(!model.items.isEmpty)
        model.setFocus(0)
        model.setFocus(model.items.count - 1, extend: true)
        return model.items.map(\.versionID)
    }

    /// File ▸ Publish…: opens the sheet on the selection and waits until it
    /// has chosen Apple Photos (there is no server) and named the photos.
    func openSheet() async throws {
        let publish = self.publish
        publish.begin()
        try #require(library.model.showsPublishSheet)
        let count = publish.versionIDs.count
        await waitUntil { !publish.isLoading && publish.photoLibraryChosen && publish.names.count == count }
    }

    /// Waits until no run holds the slot and returns the last run, ended.
    func waitForRunToEnd() async throws -> PublishRun {
        let publish = self.publish
        await waitUntil { !publish.isPublishing && publish.runs.last?.ending != nil }
        return try #require(publish.runs.last)
    }
}
