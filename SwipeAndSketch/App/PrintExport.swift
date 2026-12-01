import SwiftUI
import UniformTypeIdentifiers

// Export: a print-ready 3MF (parts named as in the Model Tree, placed on the printer's plate, with
// a preview picture) or an STL. The file is shared, or saved straight into one folder picked once,
// such as one in iCloud Drive that a slicer on a Mac opens, replacing the last version, so each
// change is one tap away from the printer (Save to Folder).

/// The Export sheet: from the project menu (all visible solids), or a selection's Export (its solids).
enum PrintSheetMode: String, Identifiable {
    case export, selection
    var id: String { rawValue }
}

/// The open Export sheet's progress (user request, November 27, 2026): the tapped way out shows a
/// spinner while the file is built, and Save to Folder says where the file went.
enum PrintExportState: Equatable {
    case working(toFolder: Bool)
    case saved(fileName: String, folder: String, at: Date)
    case failed(toFolder: Bool, message: String)
}

/// Which solids go to the printer.
enum PrintParts: String, CaseIterable {
    case visible, selected
}

extension PrintLayout {
    static var stored: PrintLayout {
        var layout = PrintLayout()
        let defaults = UserDefaults.standard
        if let placement = defaults.string(forKey: "print.placement").flatMap(Placement.init) { layout.placement = placement }
        let width = defaults.double(forKey: "print.bedWidth"), depth = defaults.double(forKey: "print.bedDepth")
        if width >= 50, width <= 2000, depth >= 50, depth <= 2000 { layout.bed = [width, depth] }
        return layout
    }
    func store() {
        let defaults = UserDefaults.standard
        defaults.set(placement.rawValue, forKey: "print.placement")
        defaults.set(bed.x, forKey: "print.bedWidth")
        defaults.set(bed.y, forKey: "print.bedDepth")
    }
    var bedTitle: String {
        PrintLayout.beds.first { $0.size == bed }?.title ?? "\(formatted(bed.x)) × \(formatted(bed.y)) mm"
    }
}

/// The folder Save to Folder remembers (a security-scoped bookmark).
enum PrintFolder {
    private static let key = "print.folderBookmark"
    static var url: URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { return nil }
        if stale, let fresh = try? url.bookmarkData() { UserDefaults.standard.set(fresh, forKey: key) }
        return url
    }
    static var name: String? { url?.lastPathComponent }
    static func remember(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        UserDefaults.standard.set(try url.bookmarkData(), forKey: key)
    }

    /// Saves an export into the chosen folder, replacing the last version, so the slicer's recent
    /// file is always the newest. Returns where it went.
    static func save(_ data: Data, named fileName: String, in folder: URL) throws -> URL {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let target = folder.appendingPathComponent(fileName)
        var coordinationError: NSError?, writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordinationError) { url in
            do { try data.write(to: url, options: .atomic) } catch { writeError = error }
        }
        if let error = coordinationError ?? writeError { throw error }
        return target
    }
}

/// Export files to share: each in a folder of its own in the temporary directory.
enum ExportFiles {
    static func temporary(_ data: Data, named fileName: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(fileName)
        try data.write(to: url, options: .atomic)
        return url
    }
}

extension ModelingSession {
    /// The solids a print would include, with their Model Tree names.
    func printParts(_ choice: PrintParts) -> [ModelExport.PrintPart] {
        switch choice {
        case .visible: return workspace.printParts(includingHidden: false)
        case .selected:
            let names = workspace.bodyNames
            return workspace.bodies.filter { selectedMembers.bodies.contains($0.id) }.map { ModelExport.PrintPart(body: $0, name: names[$0.id] ?? "Solid") }
        }
    }

    /// Each part's size and print estimate, with the filament settings in Settings.
    func partsList(_ choice: PrintParts) -> [PartsList.Entry] {
        PartsList.entries(printParts(choice).map { ($0.body, $0.name) }, settings: .stored)
    }

    /// Whether the parts fit the plate as laid out (from the solids' boxes).
    func printFits(_ choice: PrintParts) -> Bool {
        // Grouped as the 3MF prints them: an inlay sits in its solid's letters, not beside it.
        let parts = printParts(choice)
        let bounds = parts.map { try? SolidKernel.solid(for: $0.body).bounds }
        let boxes = ModelExport.printObjects(parts).compactMap { ModelExport.union($0.compactMap { bounds[$0] }) }
        return PrintLayout.Placement.offsets(for: boxes, layout: printLayout).fits
    }

    func rememberPrintFolder(_ url: URL) {
        do {
            try PrintFolder.remember(url)
            printFolderName = PrintFolder.name
        } catch {
            saveError = "That folder cannot be used. \(error.localizedDescription)"
        }
    }

    /// Writes the 3MF (print-ready) or STL off the main thread, then shares it or saves it into the
    /// chosen folder. The Export sheet stays open meanwhile, its tapped row showing the progress.
    func sendToPrinter(_ choice: PrintParts, toFolder: Bool, format: ModelExport.Format = .threeMF) {
        let parts = printParts(choice)
        guard !parts.isEmpty, !isProjectBusy else { return }
        let folder = toFolder ? PrintFolder.url : nil
        if toFolder && folder == nil { return }
        cancelTransient()
        isProjectBusy = true
        printExportState = .working(toFolder: toFolder)
        status = toFolder ? "Saving to the folder…" : "Exporting \(format.title)…"
        let layout = printLayout, name = projectName
        for item in [exportItem, printShareItem].compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: item.url.deletingLastPathComponent())
        }
        Task { [weak self] in
            // Let the spinner reach the screen before the canvas picture, which is drawn on the main
            // thread and holds it for a moment. Nothing in the row animates, so that moment cannot
            // freeze it halfway (the old title over the new one); the spinner turns on its own.
            try? await Task.sleep(for: .milliseconds(80))
            let thumbnail = self?.thumbnailProvider?()
            let result = await Task.detached(priority: .userInitiated) {
                Result { () throws -> URL in
                    let data = try ModelExport.file(parts, format: format, title: name, layout: layout, thumbnail: thumbnail)
                    let fileName = ModelExport.fileName(name, format: format)
                    if let folder { return try PrintFolder.save(data, named: fileName, in: folder) }
                    return try ExportFiles.temporary(data, named: fileName)
                }
            }.value
            self?.finishPrintExport(result, toFolder: folder != nil, format: format)
        }
    }

    private func finishPrintExport(_ result: Result<URL, any Error>, toFolder: Bool, format: ModelExport.Format) {
        isProjectBusy = false
        // Closed while working: the canvas shares the file and shows any error instead.
        let sheetOpen = printSheet != nil
        switch result {
        case .success(let url):
            donateExport(format, toFolder: toFolder)
            if toFolder {
                let folderName = url.deletingLastPathComponent().lastPathComponent
                status = "Saved \(url.lastPathComponent) to \(folderName)"
                if sheetOpen { printExportState = .saved(fileName: url.lastPathComponent, folder: folderName, at: Date()) }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                AccessibilityNotification.Announcement("Saved \(url.lastPathComponent) to \(folderName)").post()
            } else {
                printExportState = nil
                if sheetOpen { printShareItem = ExportItem(url: url) } else { exportItem = ExportItem(url: url) }
                status = "Exported \(format.title)"
            }
        case .failure(let error):
            status = "Not exported"
            let message = (toFolder ? "Could not save to the folder. " : "Export failed. ") + error.localizedDescription
            if sheetOpen { printExportState = .failed(toFolder: toFolder, message: message) } else { saveError = message }
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

/// Export, quick by default (user request, November 22, 2026): one card saying what goes out (the
/// file, its solids, about how much filament), then the two ways out, Export… (the share sheet:
/// Files, AirDrop, a slicer app) and Save to Folder (one folder picked once, the last copy replaced
/// each time). Everything else is under Options: parts, format, a 3MF's plate, the folder, and the
/// estimate. The choices are kept for next time.
struct PrintSheet: View {
    @Bindable var session: ModelingSession
    let mode: PrintSheetMode
    @State private var parts = PrintParts.visible
    @State private var showsOptions = false
    @State private var choosingFolder = false
    /// Save to Folder with no folder yet: pick one, then save there as soon as the picker closes.
    @State private var saveAfterPicking = false
    @AppStorage("export.format") private var formatName = ModelExport.Format.threeMF.rawValue
    private var format: ModelExport.Format { ModelExport.Format(rawValue: formatName) ?? .threeMF }
    /// The help card for Export, shown over the sheet (the canvas's card would be behind it).
    @State private var helpTopic: HelpTopic?

    var body: some View {
        // The sheet fits its content. A navigation stack has no height of its own, so the quick
        // page draws its own bar and Options (a form, which scrolls) asks for a height.
        ZStack {
            if showsOptions {
                NavigationStack {
                    ExportOptions(session: session, parts: $parts, formatName: $formatName) {
                        saveAfterPicking = false; choosingFolder = true
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { withAnimation(.snappy) { showsOptions = false } }
                                .accessibilityIdentifier("export.optionsDone")
                        }
                    }
                }
                .frame(idealHeight: 680)
                .transition(.move(edge: .trailing))
            } else {
                quick.transition(.move(edge: .leading))
            }
        }
        .presentationBackground(Color("ss-canvas"))
        // The picker hands over its folder after its sheet has closed, so the folder is taken
        // here rather than when the sheet closes.
        .sheet(isPresented: $choosingFolder) {
            FolderPicker(picked: folderPicked).ignoresSafeArea()
        }
        // The file is shared from here, over this sheet. Shared (saved, sent, opened in an app), the
        // export is done and both close; cancelled, Export stays open to try again.
        .sheet(item: $session.printShareItem) { item in
            ShareSheet(url: item.url) { completed in
                if completed { session.printSheet = nil }
            }
            .ignoresSafeArea()
        }
        // A save's confirmation stands for that file: changing what goes out clears it.
        .onChange(of: parts) { clearSaved() }
        .onChange(of: formatName) { clearSaved() }
        .onChange(of: session.printLayout) { clearSaved() }
        // Export from a selection (or with a group selected) starts with just its solids.
        .onAppear {
            if mode == .selection || session.selectedGroup != nil, !session.printParts(.selected).isEmpty { parts = .selected }
        }
        .tint(Color("ss-violet"))
        .preferredColorScheme(.light)
        .presentationSizing(.form.fitted(horizontal: false, vertical: true))
    }

    /// The card, then the two ways out, sized to fit (no empty sheet below them).
    private var quick: some View {
        let chosen = session.printParts(parts), total = PartsList.total(session.partsList(parts))
        let ink = Color("ss-ink"), muted = Color("ss-muted"), folder = session.printFolderName
        return VStack(alignment: .leading, spacing: 20) {
            ZStack {
                Text("Export").font(.headline).foregroundStyle(ink).accessibilityAddTraits(.isHeader)
                HStack {
                    Button(isSaved ? "Done" : "Cancel") { session.printSheet = nil }
                        .buttonStyle(.glass).controlSize(.large)
                        .accessibilityIdentifier("export.close")
                    Spacer()
                    Button { helpTopic = .export } label: {
                        SSIconGlyph(icon: .help, size: 22, color: muted).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Help").accessibilityIdentifier("export.help")
                    .popover(item: $helpTopic, arrowEdge: .top) { topic in
                        HelpPanel(session: session, topic: topic, onDrag: { _, _ in },
                                  onShowTopic: { helpTopic = $0 },
                                  onAllControls: {
                                      // The Controls guide is the workspace's sheet: it opens once Export has closed.
                                      helpTopic = nil
                                      session.printSheet = nil
                                      Task { try? await Task.sleep(for: .milliseconds(400)); session.showHelp = true }
                                  },
                                  onClose: { helpTopic = nil })
                            .presentationCompactAdaptation(.popover)
                    }
                }
            }
            .padding(.horizontal, -4)
            VStack(alignment: .leading, spacing: 8) {
                Button { withAnimation(.snappy) { showsOptions = true } } label: {
                    HStack(spacing: 14) {
                        Text(format.title)
                            .font(.system(.subheadline, design: .rounded).weight(.bold)).foregroundStyle(ink)
                            .frame(width: 48, height: 48)
                            .background(SSIcon.export.tileColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ModelExport.fileName(session.projectName, format: format))
                                .font(.headline).foregroundStyle(ink).lineLimit(1).truncationMode(.middle)
                            Text(chosen.isEmpty ? "No visible solids to export." : "\(partsSummary(chosen.count)) · about \(total.weightText) of filament")
                                .font(.subheadline).foregroundStyle(muted).monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Text("Options").font(.body.weight(.semibold)).foregroundStyle(Color("ss-violet"))
                    }
                    .padding(14).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(card)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Parts, format, plate, folder, and estimate")
                .accessibilityIdentifier("export.options")
                // Seen here too, since it changes what the slicer does.
                if format == .threeMF, !chosen.isEmpty, !session.printFits(parts) {
                    Text("Too big for one \(formatted(session.printLayout.bed.x)) × \(formatted(session.printLayout.bed.y)) mm plate; your slicer will ask to arrange the parts.")
                        .font(.footnote).foregroundStyle(Color("ss-coral")).padding(.horizontal, 14)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("export.fitWarning")
                }
            }
            VStack(spacing: 0) {
                let state = session.printExportState
                actionRow(state == .working(toFolder: false) ? "Preparing \(format.title)…" : "Export \(format.title)…",
                          detail: rowDetail(toFolder: false) ?? "Save to Files, AirDrop, or open it in a slicer app.",
                          icon: .export, mark: rowMark(toFolder: false), id: "print.share") {
                    session.sendToPrinter(parts, toFolder: false, format: format)
                }
                Divider().padding(.leading, 54)
                actionRow(state == .working(toFolder: true) ? "Saving to “\(folder ?? "Folder")”…" : folder.map { "Save to “\($0)”" } ?? "Save to Folder…",
                          detail: rowDetail(toFolder: true) ?? (folder == nil ? "Pick a folder once, such as one your slicer opens in iCloud Drive. Later saves go straight there." :
                            "Replaces the copy there, so your slicer opens the newest."),
                          icon: .send, mark: rowMark(toFolder: true), id: "print.saveToFolder") {
                    if session.isProjectBusy { return }
                    if folder == nil { saveAfterPicking = true; choosingFolder = true }
                    else { session.sendToPrinter(parts, toFolder: true, format: format) }
                }
            }
            .background(card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            // Busy, taps wait (sendToPrinter ignores them), but nothing here is disabled: the row at
            // work stays bright so its spinner reads, and only the other dims.
            .disabled(chosen.isEmpty)
            .opacity(chosen.isEmpty ? 0.45 : 1)
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var isSaved: Bool {
        if case .saved = session.printExportState { return true }
        return false
    }

    private func clearSaved() {
        if session.printExportState.map({ if case .working = $0 { return false } else { return true } }) == true {
            session.printExportState = nil
        }
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground))
    }

    /// What a way out shows beside its title: its glyph, a spinner while its file is built, a lime
    /// check once saved, or a coral one when it failed.
    private enum RowMark { case icon, working, saved, failed }

    private func rowMark(toFolder: Bool) -> RowMark {
        switch session.printExportState {
        case .working(let folder) where folder == toFolder: return .working
        case .saved where toFolder: return .saved
        case .failed(let folder, _) where folder == toFolder: return .failed
        default: return .icon
        }
    }

    /// The row's line in place of where the file goes: the save just made, or why it failed.
    private func rowDetail(toFolder: Bool) -> String? {
        switch session.printExportState {
        case .saved(let fileName, let folder, let at) where toFolder:
            return "Saved “\(fileName)” to “\(folder)” at \(at.formatted(date: .omitted, time: .shortened))."
        case .failed(let folder, let message) where folder == toFolder: return message
        default: return nil
        }
    }

    /// A way out, as in the Import sheet: a glyph, what it does, and a line on where the file goes.
    private func actionRow(_ title: String, detail: String, icon: SSIcon, mark: RowMark, id: String, action: @escaping () -> Void) -> some View {
        // The row changes at once (spinner, new title): no fade that the canvas picture, taken on the
        // main thread just after, could freeze halfway with the old title still showing.
        Button { withTransaction(Transaction(animation: nil)) { action() } } label: {
            HStack(alignment: .top, spacing: 14) {
                Group {
                    switch mark {
                    case .icon: SSIconGlyph(icon: icon, size: 26, color: Color("ss-violet"))
                    case .working: ProgressView().tint(Color("ss-violet"))
                    case .saved:
                        SSIconGlyph(icon: .done, size: 18, color: Color("ss-ink"))
                            .frame(width: 26, height: 26).background(Color("ss-lime"), in: Circle())
                    case .failed:
                        SSIconGlyph(icon: .help, size: 18, color: Color("ss-paper"))
                            .frame(width: 26, height: 26).background(Color("ss-coral"), in: Circle())
                    }
                }
                .frame(width: 26, height: 26).padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(Color("ss-ink"))
                        .contentTransition(.identity)
                    Text(detail).font(.footnote).contentTransition(.identity)
                        .foregroundStyle(mark == .saved ? Color("ss-ink") : mark == .failed ? Color("ss-coral") : Color("ss-muted"))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("\(id).detail")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 14).contentShape(Rectangle())
        }
        .buttonStyle(ExportRowStyle())
        .opacity(session.isProjectBusy && mark != .working ? 0.45 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title).accessibilityHint(detail)
        .accessibilityValue(mark == .working ? "In progress" : mark == .saved ? "Saved" : "")
        .accessibilityIdentifier(id)
    }

    /// A pressed row shades, like a list cell, without the plain style's fade back on release.
    private struct ExportRowStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background(configuration.isPressed ? Color(uiColor: .systemFill) : .clear)
                .transaction { $0.animation = nil }
        }
    }

    private func partsSummary(_ count: Int) -> String {
        let solids = count == 1 ? "1 solid" : "\(count) solids"
        switch parts {
        case .visible: return count == 1 ? "1 visible solid" : "\(count) visible solids"
        case .selected:
            if let group = session.selectedGroup, let name = session.workspace.groupNames[group] { return "\(solids) in \(name)" }
            return count == 1 ? "1 selected solid" : "\(count) selected solids"
        }
    }

    /// A folder picked for Save to Folder is remembered, then saved into at once.
    private func folderPicked(_ url: URL) {
        defer { saveAfterPicking = false }
        session.rememberPrintFolder(url)
        if saveAfterPicking, session.printFolderName != nil { session.sendToPrinter(parts, toFolder: true, format: format) }
    }
}

/// Export's Options: every setting behind the quick sheet, kept for next time (the parts only for
/// this export).
private struct ExportOptions: View {
    @Bindable var session: ModelingSession
    @Binding var parts: PrintParts
    @Binding var formatName: String
    var chooseFolder: () -> Void

    var body: some View {
        let format = ModelExport.Format(rawValue: formatName) ?? .threeMF
        let count = session.printParts(.visible).count, folder = session.printFolderName
        Form {
            Section {
                Picker("Parts", selection: $parts) {
                    Text(count == 1 ? "The visible solid" : "All \(count) visible solids").tag(PrintParts.visible)
                    if session.selectedGroup.map({ !session.workspace.contents(of: $0).bodies.isEmpty }) == true {
                        Text("The selected group").tag(PrintParts.selected)
                    } else if !session.printParts(.selected).isEmpty {
                        Text(session.printParts(.selected).count == 1 ? "The selected solid" : "The selected solids").tag(PrintParts.selected)
                    }
                }
                .accessibilityIdentifier("print.parts")
                LabeledContent("Format") {
                    Picker("Format", selection: $formatName) {
                        ForEach(ModelExport.Format.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 180)
                    .accessibilityIdentifier("export.format")
                }
            } footer: {
                Text(format == .threeMF ? "3MF is ready to print: each part keeps its Model Tree name and sits on your plate." :
                        "STL is one mesh of all the parts in millimeters, as modeled, for any slicer or mesh tool.")
            }
            if format == .threeMF {
                Section {
                    Picker("Placement", selection: $session.printLayout.placement) {
                        ForEach(PrintLayout.Placement.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).accessibilityIdentifier("print.placement")
                    Picker("Plate", selection: Binding(get: { session.printLayout.bed }, set: { session.printLayout.bed = $0 })) {
                        ForEach(PrintLayout.beds, id: \.title) { Text($0.title).tag($0.size) }
                        if !PrintLayout.beds.contains(where: { $0.size == session.printLayout.bed }) {
                            Text(session.printLayout.bedTitle).tag(session.printLayout.bed)
                        }
                    }
                    .accessibilityIdentifier("print.bed")
                    if !session.printFits(parts) {
                        Text("These parts do not all fit on one plate; your slicer will ask to arrange them.")
                            .font(.footnote).foregroundStyle(Color("ss-coral"))
                    }
                } header: { Text("Plate") } footer: {
                    Text(session.printLayout.placement == .arranged ? "Parts are laid side by side, each resting on the plate, so a lid and its box print together. Embedded text stays in its letters." :
                            "Parts keep their places in the model, lifted onto the middle of the plate.")
                }
            }
            Section {
                LabeledContent("Folder", value: folder ?? "None yet")
                    .accessibilityIdentifier("print.folder")
                Button(folder == nil ? "Choose Folder…" : "Change Folder…", action: chooseFolder)
                    .accessibilityIdentifier("print.chooseFolder")
            } header: { Text("Save to Folder") } footer: {
                Text("Each save replaces the last copy in this folder, so a slicer that opens it, such as one on your Mac through iCloud Drive, always has the newest.")
            }
            EstimateSection(session: session, parts: parts)
        }
        .scrollContentBackground(.hidden).background(Color("ss-canvas"))
        .navigationTitle("Export Options").navigationBarTitleDisplayMode(.inline)
    }
}

/// The local currency estimates are priced in (the price per kilogram is typed in it).
var estimateCurrency: String { Locale.current.currency?.identifier ?? "USD" }

/// Export's estimate: about how much filament the chosen parts take and what it costs, the parts
/// list, and the filament settings it assumed.
private struct EstimateSection: View {
    @Bindable var session: ModelingSession
    var parts: PrintParts
    // Read so the figures follow a change on the Filament page.
    @AppStorage(FilamentSettings.materialKey) private var material = FilamentSettings.Material.pla.rawValue
    @AppStorage(FilamentSettings.densityKey) private var density = FilamentSettings().customDensity
    @AppStorage(FilamentSettings.priceKey) private var price = FilamentSettings().pricePerKilogram
    @AppStorage(FilamentSettings.diameterKey) private var diameter = FilamentSettings().diameter
    @AppStorage(FilamentSettings.infillKey) private var infill = FilamentSettings().infill
    @AppStorage(FilamentSettings.wallKey) private var walls = FilamentSettings().wallThickness

    var body: some View {
        let entries = session.partsList(parts), total = PartsList.total(entries)
        Section {
            LabeledContent("Filament", value: "\(total.weightText) · \(total.lengthText)")
                .monospacedDigit().accessibilityIdentifier("export.estimate.filament")
            LabeledContent("Cost", value: total.costText(currency: estimateCurrency))
                .monospacedDigit().accessibilityIdentifier("export.estimate.cost")
            NavigationLink {
                PartsListView(session: session, entries: entries)
            } label: {
                LabeledContent("Parts List", value: entries.count == 1 ? "1 part" : "\(entries.count) parts")
            }
            .accessibilityIdentifier("export.partsList")
            NavigationLink {
                Form { FilamentSettingsSections(unit: session.lengthUnit) }
                    .navigationTitle("Filament").navigationBarTitleDisplayMode(.inline)
            } label: {
                LabeledContent("Assumes", value: FilamentSettings.stored.summary)
            }
            .accessibilityIdentifier("export.filament")
        } header: { Text("Estimate") } footer: {
            Text("About what your slicer will use, from the parts' volume and faces. The slicer's own figure is exact.")
        }
    }
}

/// Every part with its size and estimate, and the total; shared as CSV for a spreadsheet.
struct PartsListView: View {
    let session: ModelingSession
    let entries: [PartsList.Entry]

    var body: some View {
        let total = PartsList.total(entries), muted = Color("ss-muted")
        List {
            if entries.isEmpty {
                Text("No solids to list.").foregroundStyle(muted)
            }
            Section {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(entry.name).font(.headline).lineLimit(1)
                            Spacer()
                            Text(entry.estimate.weightText).monospacedDigit()
                        }
                        HStack {
                            Text(sizeText(entry.size) + " · " + session.measureText(Measurement(kind: .volume, value: entry.estimate.volume)))
                            Spacer()
                            Text(entry.estimate.costText(currency: estimateCurrency))
                        }
                        .font(.subheadline).foregroundStyle(muted).monospacedDigit()
                    }
                    .padding(.vertical, 2)
                    .accessibilityElement(children: .combine).accessibilityIdentifier("partsList.row.\(entry.name)")
                }
            } footer: {
                if !entries.isEmpty { Text("Sizes are each part's extent along X, Y, and Z.") }
            }
            if entries.count > 1 {
                Section {
                    LabeledContent("Filament", value: "\(total.weightText) · \(total.lengthText)").monospacedDigit()
                    LabeledContent("Cost", value: total.costText(currency: estimateCurrency)).monospacedDigit()
                } header: { Text("Total") }
                .accessibilityIdentifier("partsList.total")
            }
        }
        .navigationTitle("Parts List").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !entries.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: PartsList.csv(entries, currency: estimateCurrency), preview: SharePreview("\(session.projectName) Parts List")) {
                        Image(SSIcon.export.assetName).renderingMode(.template)
                    }
                    .accessibilityLabel("Share Parts List").accessibilityIdentifier("partsList.share")
                }
            }
        }
    }

    private func sizeText(_ size: SIMD3<Double>) -> String {
        let unit = session.lengthUnit
        return [size.x, size.y, size.z].map { formatted(length: $0, unit: unit) }.joined(separator: " × ") + " " + unit.symbol
    }
}

/// The filament and slicer settings estimates assume: in Settings, and one tap from Export.
struct FilamentSettingsSections: View {
    var unit: LengthUnit
    @AppStorage(FilamentSettings.materialKey) private var material = FilamentSettings.Material.pla.rawValue
    @AppStorage(FilamentSettings.densityKey) private var density = FilamentSettings().customDensity
    @AppStorage(FilamentSettings.priceKey) private var price = FilamentSettings().pricePerKilogram
    @AppStorage(FilamentSettings.diameterKey) private var diameter = FilamentSettings().diameter
    @AppStorage(FilamentSettings.infillKey) private var infill = FilamentSettings().infill
    @AppStorage(FilamentSettings.wallKey) private var walls = FilamentSettings().wallThickness

    var body: some View {
        Section {
            Picker("Material", selection: $material) {
                ForEach(FilamentSettings.Material.allCases, id: \.self) { material in
                    Text(material.density.map { "\(material.title) · \(FilamentSettings.number($0, digits: 2)) g/cm³" } ?? material.title)
                        .tag(material.rawValue)
                }
            }
            .accessibilityIdentifier("settings.filament.material")
            if material == FilamentSettings.Material.custom.rawValue {
                // Hundredths, so repeated steps never drift.
                Stepper(value: Binding(get: { density }, set: { density = ($0 * 100).rounded() / 100 }),
                        in: FilamentSettings.densityRange, step: 0.01) {
                    Text("Density: \(FilamentSettings.number(density, digits: 2)) g/cm³").monospacedDigit()
                }
                .accessibilityIdentifier("settings.filament.density")
            }
            LabeledContent("Price per kg") {
                TextField("Price per kg", value: Binding(get: { price }, set: { value in
                    if value.isFinite { price = min(FilamentSettings.priceRange.upperBound, max(FilamentSettings.priceRange.lowerBound, value)) }
                }), format: .currency(code: estimateCurrency))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 160)
                .accessibilityIdentifier("settings.filament.price")
            }
            Picker("Diameter", selection: $diameter) {
                ForEach(FilamentSettings.diameters, id: \.self) { Text("\(FilamentSettings.number($0, digits: 2)) mm").tag($0) }
            }
            .accessibilityIdentifier("settings.filament.diameter")
        } header: { Text("Filament") } footer: {
            Text("For the weight, length, and cost estimates in Export. The price is in your currency.")
        }
        Section {
            Stepper(value: Binding(get: { (infill * 100).rounded() }, set: { infill = $0 / 100 }), in: 0...100, step: 5) {
                Text("Infill: \(Int((infill * 100).rounded()))%").monospacedDigit()
            }
            .accessibilityIdentifier("settings.filament.infill")
            Stepper(value: Binding(get: { walls }, set: { walls = ($0 * 10).rounded() / 10 }), in: 0.4...3.0, step: 0.1) {
                Text("Walls: \(formatted(length: walls, unit: unit)) \(unit.symbol)").monospacedDigit()
            }
            .accessibilityIdentifier("settings.filament.walls")
        } header: { Text("Slicer") } footer: {
            Text("Estimates assume solid plastic this thick under every face and this much infill inside, as most slicers print. Match them to your slicer's settings.")
        }
    }
}

/// The system folder picker.
private struct FolderPicker: UIViewControllerRepresentable {
    var picked: (URL) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(picked: picked) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let picked: (URL) -> Void
        init(picked: @escaping (URL) -> Void) { self.picked = picked }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { urls.first.map(picked) }
    }
}
