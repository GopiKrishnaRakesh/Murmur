import XCTest
@testable import Murmur

final class TranscriptStoreTests: XCTestCase {

    private var tempURL: URL!

    override func setUpWithError() throws {
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmur-test-\(UUID().uuidString).json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempURL)
    }

    private func makeStore() -> TranscriptStore {
        TranscriptStore(fileURL: tempURL, seedIfEmpty: false)
    }

    private func session(_ title: String, text: String = "body", source: TranscriptSource = .meeting,
                          favorite: Bool = false, trashed: Bool = false, trashedAt: Date? = nil,
                          updatedAt: Date = Date()) -> TranscriptSession {
        var s = TranscriptSession(title: title, text: text, source: source)
        s.isFavorite = favorite
        s.isTrashed = trashed
        s.trashedAt = trashedAt
        s.updatedAt = updatedAt
        return s
    }

    // MARK: - Fresh store

    func testFreshStoreWithSeedDisabledIsEmpty() {
        XCTAssertTrue(makeStore().sessions.isEmpty)
    }

    // MARK: - CRUD

    func testAddPersistsAcrossInstances() {
        let store1 = makeStore()
        store1.add(session("Meeting A"))

        let store2 = makeStore()
        XCTAssertEqual(store2.sessions.count, 1)
        XCTAssertEqual(store2.sessions.first?.title, "Meeting A")
    }

    func testUpdateChangesFieldsAndBumpsUpdatedAt() {
        let store = makeStore()
        let old = Date().addingTimeInterval(-1000)
        let saved = store.add(session("Original", updatedAt: old))

        var edited = saved
        edited.title = "Renamed"
        edited.text = "New body"
        store.update(edited)

        let reloaded = store.sessions.first!
        XCTAssertEqual(reloaded.title, "Renamed")
        XCTAssertEqual(reloaded.text, "New body")
        XCTAssertGreaterThan(reloaded.updatedAt, old, "update() must bump updatedAt")
    }

    func testUpdateOnUnknownIdIsANoOp() {
        let store = makeStore()
        store.add(session("Kept"))
        var ghost = session("Ghost")
        ghost.title = "Should not appear"
        store.update(ghost)
        XCTAssertEqual(store.sessions.count, 1)
        XCTAssertEqual(store.sessions.first?.title, "Kept")
    }

    func testDeletePermanentlyRemoves() {
        let store = makeStore()
        let s = store.add(session("Bye"))
        store.delete(s.id)
        XCTAssertTrue(store.sessions.isEmpty)
    }

    // MARK: - Favorite / trash / restore

    func testToggleFavoriteFlips() {
        let store = makeStore()
        let s = store.add(session("Fav test"))
        XCTAssertFalse(store.sessions.first!.isFavorite)
        store.toggleFavorite(s.id)
        XCTAssertTrue(store.sessions.first!.isFavorite)
        store.toggleFavorite(s.id)
        XCTAssertFalse(store.sessions.first!.isFavorite)
    }

    func testTrashSetsFlagAndTimestamp() {
        let store = makeStore()
        let s = store.add(session("To trash"))
        store.trash(s.id)
        let reloaded = store.sessions.first!
        XCTAssertTrue(reloaded.isTrashed)
        XCTAssertNotNil(reloaded.trashedAt)
    }

    func testRestoreClearsFlagAndTimestamp() {
        let store = makeStore()
        let s = store.add(session("Round trip"))
        store.trash(s.id)
        store.restore(s.id)
        let reloaded = store.sessions.first!
        XCTAssertFalse(reloaded.isTrashed)
        XCTAssertNil(reloaded.trashedAt)
    }

    func testEmptyTrashRemovesOnlyTrashedItems() {
        let store = makeStore()
        let kept = store.add(session("Keep me"))
        let trashed = store.add(session("Trash me"))
        store.trash(trashed.id)

        store.emptyTrash()

        XCTAssertEqual(store.sessions.count, 1)
        XCTAssertEqual(store.sessions.first?.id, kept.id)
    }

    // MARK: - Retention / auto-purge

    func testPurgeExpiredTrashRemovesItemsPastRetention() {
        let store = makeStore()
        let stale = session("Stale", trashed: true,
                             trashedAt: Date().addingTimeInterval(-Double(TranscriptStore.trashRetentionDays + 1) * 86_400))
        let fresh = session("Fresh", trashed: true, trashedAt: Date().addingTimeInterval(-2 * 86_400))
        store.add(stale)
        store.add(fresh)

        store.purgeExpiredTrash()

        XCTAssertEqual(store.sessions.count, 1)
        XCTAssertEqual(store.sessions.first?.title, "Fresh")
    }

    func testPurgeExpiredTrashRunsAutomaticallyOnInit() {
        let store1 = makeStore()
        let stale = session("Old trash", trashed: true,
                             trashedAt: Date().addingTimeInterval(-Double(TranscriptStore.trashRetentionDays + 5) * 86_400))
        store1.add(stale)

        // A fresh instance pointed at the same file purges on init.
        let store2 = makeStore()
        XCTAssertTrue(store2.sessions.isEmpty, "Expired trash should be purged automatically on load")
    }

    func testDaysLeftInTrashIsNilForNonTrashedItem() {
        let store = makeStore()
        let s = store.add(session("Active"))
        XCTAssertNil(store.daysLeftInTrash(s))
    }

    func testDaysLeftInTrashCountsDownAndNeverGoesNegative() {
        let store = makeStore()
        let justTrashed = session("Just now", trashed: true, trashedAt: Date())
        let s = store.add(justTrashed)
        XCTAssertEqual(store.daysLeftInTrash(store.sessions.first { $0.id == s.id }!), TranscriptStore.trashRetentionDays)

        let almostExpired = session("Almost", trashed: true,
                                     trashedAt: Date().addingTimeInterval(-Double(TranscriptStore.trashRetentionDays + 3) * 86_400))
        let s2 = store.add(almostExpired)
        XCTAssertEqual(store.daysLeftInTrash(store.sessions.first { $0.id == s2.id }!), 0,
                       "Days left must clamp at 0, never go negative")
    }

    // MARK: - Filtering / search / tabs

    func testFilteredAllNotesExcludesTrashed() {
        let store = makeStore()
        store.add(session("Visible"))
        let t = store.add(session("Hidden"))
        store.trash(t.id)

        let visible = store.filtered("", tab: .allNotes)
        XCTAssertEqual(visible.count, 1)
        XCTAssertEqual(visible.first?.title, "Visible")
    }

    func testFilteredRecordingsOnlyMeetingSource() {
        let store = makeStore()
        store.add(session("A meeting", source: .meeting))
        store.add(session("A dictation", source: .dictation))

        let recordings = store.filtered("", tab: .recordings)
        XCTAssertEqual(recordings.count, 1)
        XCTAssertEqual(recordings.first?.title, "A meeting")
    }

    func testFilteredFavoritesOnlyFavoritedAndNotTrashed() {
        let store = makeStore()
        let fav = store.add(session("Fav", favorite: true))
        store.add(session("Not fav", favorite: false))
        let trashedFav = store.add(session("Trashed fav", favorite: true))
        store.trash(trashedFav.id)

        let favs = store.filtered("", tab: .favorites)
        XCTAssertEqual(favs.count, 1)
        XCTAssertEqual(favs.first?.id, fav.id)
    }

    func testFilteredTrashOnlyTrashed() {
        let store = makeStore()
        store.add(session("Active"))
        let t = store.add(session("Trashed"))
        store.trash(t.id)

        let trash = store.filtered("", tab: .trash)
        XCTAssertEqual(trash.count, 1)
        XCTAssertEqual(trash.first?.id, t.id)
    }

    func testSearchMatchesTitleCaseInsensitive() {
        let store = makeStore()
        store.add(session("Weekly Design Sync"))
        store.add(session("Investor Update"))

        XCTAssertEqual(store.filtered("design", tab: .allNotes).count, 1)
        XCTAssertEqual(store.filtered("DESIGN", tab: .allNotes).count, 1)
        XCTAssertEqual(store.filtered("nonexistent", tab: .allNotes).count, 0)
    }

    func testSearchMatchesBodyText() {
        let store = makeStore()
        store.add(session("Untitled", text: "we discussed the quarterly roadmap"))
        XCTAssertEqual(store.filtered("roadmap", tab: .allNotes).count, 1)
    }

    func testCountMatchesFilteredCount() {
        let store = makeStore()
        store.add(session("One", source: .meeting))
        store.add(session("Two", source: .dictation))
        XCTAssertEqual(store.count(for: .allNotes), store.filtered("", tab: .allNotes).count)
        XCTAssertEqual(store.count(for: .recordings), 1)
    }

    func testFilteredSortsNewestFirst() {
        let store = makeStore()
        let older = session("Older", updatedAt: Date().addingTimeInterval(-500))
        let newer = session("Newer", updatedAt: Date())
        store.add(older)
        store.add(newer)

        let items = store.filtered("", tab: .allNotes)
        XCTAssertEqual(items.first?.title, "Newer")
        XCTAssertEqual(items.last?.title, "Older")
    }
}
