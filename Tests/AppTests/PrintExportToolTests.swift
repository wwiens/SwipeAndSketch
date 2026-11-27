import XCTest
import simd
@testable import SwipeAndSketch

/// Export (3MF or STL) and Save to Folder through the session.
@MainActor final class PrintExportToolTests: CanvasTestCase {

    /// App preferences these tests change, put back afterwards (hosted tests share the app's settings).
    private static let preferenceKeys = ["fitClearance", "print.folderBookmark", "print.placement", "print.bedWidth", "print.bedDepth"] + FilamentSettings.keys
    private var savedPreferences: [String: Any] = [:]
    override func setUp() async throws {
        try await super.setUp()
        savedPreferences = Dictionary(uniqueKeysWithValues: Self.preferenceKeys.compactMap { key in UserDefaults.standard.object(forKey: key).map { (key, $0) } })
    }
    override func tearDown() async throws {
        for key in Self.preferenceKeys { UserDefaults.standard.set(savedPreferences[key], forKey: key) }
        try await super.tearDown()
    }
    func settled(_ session: ModelingSession) async throws {
        for _ in 0..<500 where session.isProjectBusy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(session.isProjectBusy)
    }

    func testExport3MFIsNamedLaidOutAndPictured() async throws {
        let (session, controller) = boxScene()
        defer { withExtendedLifetime(controller) {} }
        session.chooseTool(.fitTest)
        let parts = session.printParts(.visible)
        XCTAssertEqual(parts.map(\.name), ["Body 01", "Body 02", "Body 03"])
        session.select(.body(session.workspace.bodies[1].id))
        XCTAssertEqual(session.printParts(.selected).map(\.name), ["Body 02"])
        session.printLayout = PrintLayout(placement: .arranged, bed: [256, 256])
        XCTAssertTrue(session.printFits(.visible))
        XCTAssertEqual(PrintLayout.stored.bed, [256, 256], "Remembered")
        session.printLayout.bed = [60, 60]
        XCTAssertFalse(session.printFits(.visible), "Too small a plate")
        session.printLayout.bed = [256, 256]

        XCTAssertNotNil(session.thumbnailProvider?(), "The canvas supplies a preview picture")
        session.sendToPrinter(.visible, toFolder: false)
        try await settled(session)
        let url = try XCTUnwrap(session.exportItem?.url)
        XCTAssertEqual(url.pathExtension, "3mf")
        let data = try Data(contentsOf: url)
        XCTAssertEqual(data.prefix(2), Data("PK".utf8))
        XCTAssertNotNil(data.range(of: Data("Metadata/thumbnail.png".utf8)), "The preview is packaged")
        XCTAssertEqual(session.status, "Exported 3MF")
    }

    func testSendToSlicerSavesIntoThePrintFolderAndReplacesTheLastVersion() async throws {
        let (session, _) = boxScene()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Prints-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        session.rememberPrintFolder(folder)
        XCTAssertEqual(session.printFolderName, folder.lastPathComponent)
        session.printSheet = .export
        session.sendToPrinter(.visible, toFolder: true)
        XCTAssertEqual(session.printSheet, .export, "The sheet stays open while saving")
        XCTAssertEqual(session.printExportState, .working(toFolder: true), "Its row shows a spinner")
        try await settled(session)
        let file = folder.appendingPathComponent("Untitled Project.3mf")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(session.status, "Saved Untitled Project.3mf to \(folder.lastPathComponent)")
        guard case .saved(let fileName, let folderName, _) = session.printExportState else { return XCTFail("The save is confirmed in the sheet") }
        XCTAssertEqual(fileName, "Untitled Project.3mf")
        XCTAssertEqual(folderName, folder.lastPathComponent)
        let first = try Data(contentsOf: file)
        session.chooseTool(.fitTest)
        session.sendToPrinter(.visible, toFolder: true)
        try await settled(session)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".3mf") }.count, 1, "Replaced, not duplicated")
        XCTAssertGreaterThan(try Data(contentsOf: file).count, first.count, "The newest version, with the coupon")
    }

    func testExportSTLOfTheSelectionSharesOrGoesToThePrintFolder() async throws {
        let (session, controller) = boxScene()
        defer { withExtendedLifetime(controller) {} }
        session.chooseTool(.fitTest)
        XCTAssertEqual(session.printParts(.visible).count, 3)
        session.select(.body(session.workspace.bodies[0].id))
        session.sendToPrinter(.selected, toFolder: false, format: .stl)
        try await settled(session)
        let url = try XCTUnwrap(session.exportItem?.url)
        XCTAssertEqual(url.pathExtension, "stl")
        XCTAssertEqual(session.status, "Exported STL")
        let selected = try Data(contentsOf: url)
        let triangles = { (data: Data) in data.subdata(in: 80..<84).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) } }
        XCTAssertEqual(UInt32(selected.count), 84 + 50 * triangles(selected), "Binary STL")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Prints-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        session.rememberPrintFolder(folder)
        session.printSheet = .export
        session.sendToPrinter(.visible, toFolder: true, format: .stl)
        try await settled(session)
        XCTAssertEqual(session.printSheet, .export, "The sheet stays open with the confirmation")
        let file = folder.appendingPathComponent("Untitled Project.stl")
        XCTAssertEqual(session.status, "Saved Untitled Project.stl to \(folder.lastPathComponent)")
        XCTAssertGreaterThan(triangles(try Data(contentsOf: file)), triangles(selected), "All visible solids, more than the one selected")
    }

    func testExportFromTheOpenSheetSharesFromItAndClosingClearsItsProgress() async throws {
        let (session, controller) = boxScene()
        defer { withExtendedLifetime(controller) {} }
        session.printSheet = .export
        session.sendToPrinter(.visible, toFolder: false)
        XCTAssertEqual(session.printSheet, .export, "The sheet stays open while the file is built")
        XCTAssertEqual(session.printExportState, .working(toFolder: false))
        XCTAssertTrue(session.isProjectBusy, "A second tap waits")
        try await settled(session)
        let url = try XCTUnwrap(session.printShareItem?.url, "Shared from the Export sheet")
        XCTAssertEqual(url.pathExtension, "3mf")
        XCTAssertNil(session.exportItem, "Not from the canvas, which cannot present over the sheet")
        XCTAssertNil(session.printExportState)

        session.printExportState = .saved(fileName: "a.3mf", folder: "Prints", at: Date())
        session.printSheet = nil
        XCTAssertNil(session.printExportState, "Closing the sheet clears its confirmation")
    }

    func testPartsListAndEstimateFollowTheChosenPartsAndFilament() {
        let (session, controller) = boxScene()
        defer { withExtendedLifetime(controller) {} }
        FilamentSettings().store()
        session.chooseTool(.fitTest)
        let visible = session.partsList(.visible)
        XCTAssertEqual(visible.map(\.name), ["Body 01", "Body 02", "Body 03"])
        XCTAssertEqual(visible[0].size.x, 60, accuracy: 1e-6)
        XCTAssertEqual(visible[0].size.y, 40, accuracy: 1e-6)
        XCTAssertEqual(visible[0].size.z, 20, accuracy: 1e-6)
        XCTAssertEqual(visible[0].estimate.volume, 60 * 40 * 20, accuracy: 1e-3)
        XCTAssertTrue(visible.allSatisfy { $0.estimate.grams > 0 && $0.estimate.grams < $0.estimate.volume / 1000 * 1.24 },
                      "Less than solid plastic at 15% infill")

        session.select(.body(session.workspace.bodies[1].id))
        XCTAssertEqual(session.partsList(.selected).map(\.name), ["Body 02"])

        // Changing the filament changes the estimate, not the parts.
        let pla = visible[0].estimate
        var heavier = FilamentSettings()
        heavier.infill = 1
        heavier.pricePerKilogram = 40
        heavier.store()
        let solid = session.partsList(.visible)[0].estimate
        XCTAssertEqual(solid.grams, 48 * 1.24, accuracy: 1e-3, "100% infill: the whole 48 cm³")
        XCTAssertEqual(solid.cost, solid.grams / 1000 * 40, accuracy: 1e-9)
        XCTAssertGreaterThan(solid.grams, pla.grams)
    }
}
