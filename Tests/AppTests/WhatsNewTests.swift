import XCTest
@testable import SwipeAndSketch

/// What's New shows each note once: not on a new install (the quick start shows instead), then
/// only the notes a later build adds.
final class WhatsNewTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "WhatsNewTests"

    override func setUp() {
        super.setUp()
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func note(_ id: String, _ kind: WhatsNewNote.Kind = .new) -> WhatsNewNote {
        WhatsNewNote(id: id, kind: kind, icon: .help, title: id, detail: id)
    }

    @MainActor func testANewInstallSkipsTheNotesAndCountsThemSeen() {
        let releases = [WhatsNewRelease(version: "1.3", notes: [note("a", .changed), note("b")])]
        XCTAssertEqual(WhatsNew.launchReleases(quickStartShows: true, releases: releases, defaults: defaults), [])
        XCTAssertEqual(WhatsNew.launchReleases(quickStartShows: false, releases: releases, defaults: defaults), [],
                       "The next launch of the same build shows nothing")
    }

    @MainActor func testAnUpdateShowsTheNotesOnceThenOnlyWhatALaterBuildAdds() {
        var releases = [WhatsNewRelease(version: "1.3", notes: [note("a", .changed), note("b")])]
        let first = WhatsNew.launchReleases(quickStartShows: false, releases: releases, defaults: defaults)
        XCTAssertEqual(first, releases)
        XCTAssertEqual(first.first?.changed.map(\.id), ["a"])
        XCTAssertEqual(first.first?.added.map(\.id), ["b"])
        WhatsNew.markSeen(first, in: defaults)
        XCTAssertEqual(WhatsNew.launchReleases(quickStartShows: false, releases: releases, defaults: defaults), [])

        // A later build: one more note in 1.3, and a new release.
        releases = [WhatsNewRelease(version: "1.4", notes: [note("d")]),
                    WhatsNewRelease(version: "1.3", notes: [note("a", .changed), note("b"), note("c")])]
        let later = WhatsNew.launchReleases(quickStartShows: false, releases: releases, defaults: defaults)
        XCTAssertEqual(later.map(\.version), ["1.4", "1.3"])
        XCTAssertEqual(later.map { $0.notes.map(\.id) }, [["d"], ["c"]])
    }

    @MainActor func testShippedNotesAreBriefWithUniqueIDs() {
        let notes = WhatsNew.releases.flatMap(\.notes)
        XCTAssertFalse(notes.isEmpty)
        XCTAssertEqual(Set(notes.map(\.id)).count, notes.count, "Every note needs its own id")
        XCTAssertEqual(Set(WhatsNew.releases.map(\.version)).count, WhatsNew.releases.count)
        for release in WhatsNew.releases { XCTAssertLessThanOrEqual(release.notes.count, 10, "Keep What's New brief") }
        for note in notes { XCTAssertLessThanOrEqual(note.detail.count, 240, "\(note.id) is too long") }
    }
}
