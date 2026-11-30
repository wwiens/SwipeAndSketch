import SwiftUI

private let ink = Color("ss-ink")
private let muted = Color("ss-muted")
private let violet = Color("ss-violet")
private let coral = Color("ss-coral")
private let paper = Color("ss-paper")
private let hairline = Color("ss-border")
private let card = Color("ss-white")

/// One line of a release's notes. `id` is stable: once a note has been shown it is never shown
/// again by itself, so a later build only brings up the notes it adds.
struct WhatsNewNote: Identifiable, Equatable {
    enum Kind { case changed, new }
    let id: String
    let kind: Kind
    let icon: SSIcon
    let title: String
    let detail: String
}

/// The notes for one version, newest release first in `WhatsNew.releases`.
struct WhatsNewRelease: Identifiable, Equatable {
    let version: String
    let notes: [WhatsNewNote]
    var id: String { version }
    var changed: [WhatsNewNote] { notes.filter { $0.kind == .changed } }
    var added: [WhatsNewNote] { notes.filter { $0.kind == .new } }
}

/// What's New (November 30, 2026): the first time a build with notes the user hasn't seen opens,
/// Home shows them once. Notes that change how a tool is used come first, under Works Differently.
/// A new install sees the quick start instead, and the notes it would have shown count as seen.
/// About shows every release's notes again.
///
/// Adding notes for a build: add a release at the top of `releases` (or notes to the newest one),
/// each with a new `id`. Keep them short: one sentence each, a handful per release.
enum WhatsNew {
    static let releases: [WhatsNewRelease] = [
        WhatsNewRelease(version: "1.3", notes: [
            WhatsNewNote(id: "1.3.assistant-keys", kind: .changed, icon: .assistant, title: "The assistant uses your own API key",
                         detail: "Apple's models are no longer offered. Add a key for \(AIProvider.offeredNames) in Settings ▸ AI Providers to keep using the assistant; usage is billed to your account with that company."),
            WhatsNewNote(id: "1.3.export-sheet", kind: .changed, icon: .export, title: "A quicker Export",
                         detail: "Export… opens a short sheet with Export 3MF/STL… and Save to Folder, which replaces Send to Slicer. Parts, plate layout, and the filament estimate are under Options."),
            WhatsNewNote(id: "1.3.text-sketch", kind: .changed, icon: .text, title: "Text is a sketch",
                         detail: "New text is a sketch of letters you place exactly, then move, pattern, or extrude like any sketch. Text made earlier edits as before."),
            WhatsNewNote(id: "1.3.finish-zero", kind: .changed, icon: .fillet, title: "Fillet and Chamfer start at 0",
                         detail: "Each new fillet or chamfer starts at 0 instead of repeating the last size; drag or type the size you want."),
            WhatsNewNote(id: "1.3.radial-arcs", kind: .changed, icon: .more, title: "Tool groups open beside the group",
                         detail: "In the radial toolbar a group's tools fan out next to it and the wheel stays put; choosing a tool folds the wheel back."),
            WhatsNewNote(id: "1.3.holes", kind: .new, icon: .hole, title: "Nut traps, magnet pockets, and more sizes",
                         detail: "Hole adds Nut Trap and Magnet types, M6 and M8, and inch sizes. A selected flat face offers Hole, Peg & Socket, and Text directly."),
            WhatsNewNote(id: "1.3.embedded-text", kind: .new, icon: .text, title: "Embedded text and any font",
                         detail: "Embedded text sinks the letters and fills them with an inlay solid for a second color. Text can use any font installed on your iPad."),
            WhatsNewNote(id: "1.3.sketch-placement", kind: .new, icon: .align, title: "Put sketches onto solids",
                         detail: "Drop a whole sketch's widget center on a corner, edge, or face center, or use Align, to move the sketch onto a solid."),
            WhatsNewNote(id: "1.3.project-outlines", kind: .new, icon: .project, title: "Project SVG outlines",
                         detail: "Project takes an outline or a whole imported drawing from the Model Tree.")
        ])
    ]

    /// The ids of every note the user has been shown (or, on a new install, skipped).
    static let seenKey = "whatsNew.seen"

    /// The releases holding notes not in `seen`, each with only those notes.
    static func unseen(_ releases: [WhatsNewRelease], seen: Set<String>) -> [WhatsNewRelease] {
        releases.compactMap { release in
            let notes = release.notes.filter { !seen.contains($0.id) }
            return notes.isEmpty ? nil : WhatsNewRelease(version: release.version, notes: notes)
        }
    }

    static func seen(in defaults: UserDefaults) -> Set<String> {
        Set(defaults.stringArray(forKey: seenKey) ?? [])
    }

    static func markSeen(_ releases: [WhatsNewRelease], in defaults: UserDefaults = .standard) {
        let ids = seen(in: defaults).union(releases.flatMap { $0.notes.map(\.id) })
        defaults.set(ids.sorted(), forKey: seenKey)
    }

    /// What Home shows as it opens: nothing on a new install, which gets the quick start and counts
    /// every note as seen; otherwise the notes not yet seen. Never under tests (Debug builds show
    /// every release with `--whats-new`).
    static func onLaunch(quickStartShows: Bool, releases: [WhatsNewRelease] = releases,
                         defaults: UserDefaults = .standard) -> [WhatsNewRelease] {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--whats-new") { return releases }
        if arguments.contains(where: { $0.hasPrefix("--ui-testing") }) || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return []
        }
        #endif
        return launchReleases(quickStartShows: quickStartShows, releases: releases, defaults: defaults)
    }

    /// `onLaunch` without the test switches.
    static func launchReleases(quickStartShows: Bool, releases: [WhatsNewRelease], defaults: UserDefaults) -> [WhatsNewRelease] {
        if quickStartShows {
            markSeen(releases, in: defaults)
            return []
        }
        return unseen(releases, seen: seen(in: defaults))
    }
}

/// The What's New card: per release, Works Differently (Coral) then New, and Continue.
struct WhatsNewView: View {
    let releases: [WhatsNewRelease]
    var onDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    ForEach(releases) { release in
                        VStack(alignment: .leading, spacing: 18) {
                            if releases.count > 1 {
                                Text("Version \(release.version)").font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(ink)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            if !release.changed.isEmpty {
                                section("Works differently", color: coral, notes: release.changed, release: release)
                            }
                            if !release.added.isEmpty {
                                section("New", color: violet, notes: release.added, release: release)
                            }
                        }
                    }
                }
                .padding(.horizontal, 36).padding(.top, 34).padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Rectangle().fill(hairline).frame(height: 1)
            HStack {
                Spacer()
                Button(action: onDone) {
                    Text("Continue").font(.system(size: 17, weight: .semibold)).foregroundStyle(paper)
                        .padding(.horizontal, 26).frame(height: 46)
                        .background(violet, in: Capsule())
                }
                .buttonStyle(.plain).accessibilityIdentifier("whatsnew.done")
            }
            .padding(.horizontal, 28).padding(.vertical, 16)
        }
        .background(card.ignoresSafeArea())
        .tint(violet)
        .preferredColorScheme(.light)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            SSIconGlyph(icon: .brand, size: 40)
                .frame(width: 64, height: 64)
                .background(violet, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("What's New").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(ink)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("whatsnew.title")
                if releases.count == 1, let release = releases.first {
                    Text("Swipe & Sketch \(release.version)").font(.system(size: 17)).foregroundStyle(muted)
                }
            }
        }
    }

    private func section(_ title: String, color: Color, notes: [WhatsNewNote], release: WhatsNewRelease) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title.uppercased()).font(.system(size: 13, weight: .bold)).tracking(0.6).foregroundStyle(color)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("whatsnew.section.\(release.version).\(notes.first?.kind == .changed ? "changed" : "new")")
            ForEach(notes) { note in
                HStack(alignment: .top, spacing: 14) {
                    SSIconTile(icon: note.icon).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(note.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(ink)
                        Text(note.detail).font(.system(size: 15)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("whatsnew.note.\(note.id)")
            }
        }
    }
}
