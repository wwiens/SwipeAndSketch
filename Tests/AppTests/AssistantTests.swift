import XCTest
import UIKit
@testable import SwipeAndSketch

/// The assistant panel's review flow, with the model replaced by scripted workbench changes, and
/// (opt-in) live requests through the real engine.
@MainActor final class AssistantTests: XCTestCase {
    func boxScene() -> ModelingSession {
        let session = ModelingSession(inMemory: true)
        session.addShape(.init(kind: .rectangle, plane: .top, start: .init(x: -30, y: -20), end: .init(x: 30, y: 20)))
        session.beginExtrusion(); session.extrusionDepth = 20; session.confirmExtrusion()
        return session
    }

    /// A controller whose "model" runs `script` on the workbench and replies with `reply`.
    func controller(_ session: ModelingSession, reply: String = "Done.",
                    script: @escaping (inout AssistantWorkbench) throws -> Void) -> AssistantController {
        let assistant = AssistantController(session: session)
        assistant.responder = { _, workspace, selection, _, onActivity, _ in
            onActivity("Working")
            var bench = AssistantWorkbench(workspace: workspace, selection: selection)
            try script(&bench)
            return AssistantEngine.Turn(reply: reply, bench: bench, backend: .onDevice)
        }
        return assistant
    }

    func waitUntilIdle(_ assistant: AssistantController) async {
        for _ in 0..<400 where assistant.isWorking { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(assistant.isWorking)
    }

    func testBackgroundDefaultsNotificationUpdatesTheAssistantOnMainActor() async throws {
        let saved = UserDefaults.standard.string(forKey: "assistant.model")
        defer { UserDefaults.standard.set(saved, forKey: "assistant.model") }
        let assistant = AssistantController(session: ModelingSession(inMemory: true))
        let target: AssistantModelChoice = assistant.choice == .automatic ? .claude : .automatic
        await Task.detached {
            UserDefaults.standard.set(target.rawValue, forKey: "assistant.model")
            // Notifications may arrive on a cooperative executor.
            NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
        }.value
        for _ in 0..<200 where assistant.choice != target { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(assistant.choice, target)
    }

    func testBackgroundCredentialNotificationSafelyStopsAnAssistantRequest() async throws {
        let assistant = AssistantController(session: ModelingSession(inMemory: true))
        assistant.responder = { _, workspace, _, _, _, _ in
            try await Task.sleep(for: .seconds(10))
            return AssistantEngine.Turn(reply: "Done", bench: AssistantWorkbench(workspace: workspace), backend: .onDevice)
        }
        assistant.send("Wait for credentials to change")
        XCTAssertTrue(assistant.isWorking)
        await Task.detached {
            NotificationCenter.default.post(name: ClaudeCredentials.didChange, object: nil)
            NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        }.value
        await waitUntilIdle(assistant)
        XCTAssertFalse(assistant.isWorking)
    }

    func testModelGuideShowsItselfOnceAndNeverInTests() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "model-guide-\(UUID().uuidString)"))
        XCTAssertTrue(AssistantModelGuide.showsOnOpen(defaults: defaults, arguments: [], environment: [:]))
        XCTAssertFalse(AssistantModelGuide.showsOnOpen(defaults: defaults, arguments: ["--ui-testing"], environment: [:]))
        XCTAssertFalse(AssistantModelGuide.showsOnOpen(defaults: defaults, arguments: [], environment: ["XCTestConfigurationFilePath": "x"]))
        XCTAssertTrue(AssistantModelGuide.showsOnOpen(defaults: defaults, arguments: ["--ui-testing", "--ui-testing-model-guide"], environment: [:]))
        defaults.set(true, forKey: AssistantModelGuide.shownKey)
        XCTAssertFalse(AssistantModelGuide.showsOnOpen(defaults: defaults, arguments: [], environment: [:]))
        XCTAssertFalse(AssistantModelGuide.showsOnOpen(defaults: defaults, arguments: ["--ui-testing", "--ui-testing-model-guide"], environment: [:]))
    }

    func testModelGuideCoversEveryChoiceAndStartsOnAutomatic() {
        XCTAssertEqual(AssistantModelChoice.stored(nil), .automatic, "a new install starts on Apple's models")
        XCTAssertEqual(AssistantModelChoice.stored("claude"), .claude, "a stored choice is kept")
        for choice in AssistantModelChoice.allCases {
            XCTAssertFalse(AssistantModelGuide.summary(choice).isEmpty)
        }
        XCTAssertEqual(AssistantModelGuide.name(.claude), "Claude")
        XCTAssertEqual(AssistantModelGuide.name(.onDevice), "On device")
    }

    func testChangesPreviewUntilKeptAsOneUndoStep() async throws {
        let session = boxScene()
        let before = session.workspace
        let assistant = controller(session) { try $0.finish(.fillet, body: "Body 01", edges: "vertical", size: 3) }
        assistant.send("Round the vertical edges 3 mm")
        XCTAssertTrue(session.isAssistantWorking)
        XCTAssertTrue(session.isEditingBlocked, "the document waits while the assistant works")
        await waitUntilIdle(assistant)

        XCTAssertTrue(session.isReviewingAssistant)
        XCTAssertEqual(session.workspace, before, "nothing is committed before Keep")
        XCTAssertEqual(session.displayWorkspace.bodies[0].finishes.count, 1, "the canvas shows the preview")
        XCTAssertTrue(session.isEditingBlocked, "editing waits for Keep or Discard")
        XCTAssertEqual(assistant.pendingChanges, ["Fillet 3 mm on 4 edges of Body 01"])
        XCTAssertEqual(assistant.messages.map(\.role), [.user, .assistant])
        XCTAssertEqual(assistant.messages[1].review, .pending)

        assistant.keep()
        XCTAssertFalse(session.isReviewingAssistant)
        XCTAssertEqual(session.workspace.bodies[0].finishes.count, 1)
        XCTAssertEqual(session.selection, .body(session.workspace.bodies[0].id), "what changed is selected")
        XCTAssertEqual(assistant.messages[1].review, .kept)
        session.undo()
        XCTAssertEqual(session.workspace, before, "Keep is a single undo step")
    }

    func testNativeTemplateIsAPreviewAndKeepingBothPartsIsOneUndoStep() async throws {
        let session = ModelingSession(inMemory: true)
        let before = session.workspace
        let assistant = controller(session) { bench in
            try bench.addSlipLidBox(.init(reference: .closed, width: 64, depth: 44, height: 24, wall: 2, radius: 6, clearance: 0.2, vents: false))
        }
        assistant.send("Make a closed enclosure with a slip-on lid.")
        await waitUntilIdle(assistant)
        XCTAssertEqual(session.workspace, before)
        XCTAssertEqual(session.displayWorkspace.bodies.count, 2)
        XCTAssertEqual(session.displayWorkspace.groups.count, 1)
        assistant.keep()
        XCTAssertEqual(session.workspace.bodies.count, 2)
        session.undo()
        XCTAssertEqual(session.workspace, before)
        assistant.send("Make it again")
        await waitUntilIdle(assistant)
        assistant.keep()
        XCTAssertEqual(session.workspace.bodies.count, 2)
        XCTAssertFalse(session.isReviewingAssistant)
        session.undo()
        XCTAssertEqual(session.displayWorkspace, before)
    }

    func testUnmetRequirementIsShownWithoutCommittingOrBlockingDiscard() async throws {
        let session = boxScene(), before = session.workspace
        let assistant = AssistantController(session: session)
        assistant.responder = { request, workspace, selection, _, _, _ in
            var bench = AssistantWorkbench(workspace: workspace, selection: selection)
            let plan = try AssistantRequirementPlan([.init(quote: request, kind: "bodySize", target: "Body 01", expected: [60, 40, 20])],
                                                    request: request, workspace: workspace, selection: selection)
            try bench.setDimension(item: "Body 01", dimension: "depth", value: 10)
            return AssistantEngine.Turn(reply: "Done.", bench: bench, backend: .onDevice, requirements: plan.evaluate(in: bench.workspace))
        }
        assistant.send("Keep the block 60 by 40 by 20 mm.")
        await waitUntilIdle(assistant)
        XCTAssertEqual(assistant.messages.last?.requirements?.results.first?.status, .unmet)
        XCTAssertEqual(session.workspace, before)
        XCTAssertEqual(session.displayWorkspace.bodies[0].depth, 10)
        assistant.discard()
        XCTAssertEqual(session.displayWorkspace, before)
        XCTAssertFalse(session.isReviewingAssistant)
    }

    /// November 7, 2026: a correct answer to a question showed a red "0 passed · 0 unmet · 2 not
    /// checked" card. Checks describe a draft, so a reply that changes nothing shows none.
    func testAQuestionShowsNoRequirementCard() async throws {
        let session = boxScene()
        let assistant = AssistantController(session: session)
        assistant.responder = { request, workspace, selection, _, _, _ in
            let plan = try AssistantRequirementPlan([.init(quote: "How big is the box", kind: "notChecked", expected: [])],
                                                    request: request, workspace: workspace, selection: selection)
            return AssistantEngine.Turn(reply: "It is 60 × 40 × 20 mm.", bench: AssistantWorkbench(workspace: workspace, selection: selection),
                                        backend: .onDevice, requirements: plan.evaluate(in: workspace))
        }
        assistant.send("How big is the box, and will it fit on a 256 mm print bed?")
        await waitUntilIdle(assistant)
        XCTAssertEqual(assistant.messages.last?.text, "It is 60 × 40 × 20 mm.")
        XCTAssertNil(assistant.messages.last?.requirements)
        // A change without a checklist shows none either.
        let edit = controller(session) { try $0.finish(.fillet, body: "Body 01", edges: "vertical", size: 3) }
        edit.send("Round the vertical edges 3 mm")
        await waitUntilIdle(edit)
        XCTAssertNil(edit.messages.last?.requirements)
        XCTAssertFalse(edit.messages.last?.changes.isEmpty ?? true)
    }

    /// November 7, 2026: the model repeated an edit twelve times against a check it could not
    /// satisfy. Edits that leave the same checks unmet, unchanged, are told to stop.
    func testRepeatedEditsThatLeaveTheSameCheckUnmetAreToldToStop() async throws {
        let session = boxScene()
        let request = "Keep Body 01 60 by 40 by 20 mm."
        let context = AssistantContext()
        context.reset(workspace: session.workspace, selection: nil, request: request)
        _ = context.recordRequirements([.init(quote: request, kind: "bodySize", target: "Body 01", expected: [60, 40, 20])])
        let first = await context.run("Resizing") { try $0.setDimension(item: "Body 01", dimension: "depth", value: 10) }
        XCTAssertTrue(first.contains("unmet"))
        XCTAssertFalse(first.contains("Do not repeat it"))
        let second = await context.run("Renaming") { try $0.rename(item: "Body 01", to: "Block") }
        XCTAssertFalse(second.contains("Do not repeat it"), "Two edits may share an intermediate unmet check")
        let third = await context.run("Renaming") { try $0.rename(item: "Block", to: "Block 2") }
        XCTAssertTrue(third.contains("Do not repeat it"), third)
        // A step that changes the unmet check starts the count again.
        let fixed = await context.run("Resizing") { try $0.setDimension(item: "Block 2", dimension: "depth", value: 15) }
        XCTAssertFalse(fixed.contains("Do not repeat it"))
        context.reset(workspace: session.workspace, selection: nil, request: request)
        _ = context.recordRequirements([.init(quote: request, kind: "bodySize", target: "Body 01", expected: [60, 40, 20])])
        let again = await context.run("Resizing") { try $0.setDimension(item: "Body 01", dimension: "depth", value: 10) }
        XCTAssertFalse(again.contains("Do not repeat it"))
    }

    func testAResetDropsTheReviewAndAnyLateResult() async throws {
        // The document was reloaded from its file: changes built on the old contents must not apply.
        let session = boxScene()
        let before = session.workspace
        let assistant = controller(session) { try $0.finish(.fillet, body: "Body 01", edges: "vertical", size: 3) }
        assistant.send("Round the vertical edges 3 mm")
        await waitUntilIdle(assistant)
        XCTAssertTrue(session.isReviewingAssistant)
        session.resetAssistant()
        XCTAssertFalse(session.isReviewingAssistant)
        XCTAssertEqual(session.displayWorkspace, before)
        XCTAssertEqual(assistant.messages[1].review, .discarded)

        assistant.responder = { _, workspace, selection, _, _, _ in
            try? await Task.sleep(for: .milliseconds(150))
            var bench = AssistantWorkbench(workspace: workspace, selection: selection)
            try bench.finish(.chamfer, body: "Body 01", edges: "top", size: 1)
            return AssistantEngine.Turn(reply: "Done.", bench: bench, backend: .onDevice)
        }
        assistant.send("Chamfer the top edges 1 mm")
        session.resetAssistant()
        await waitUntilIdle(assistant)
        XCTAssertFalse(session.isReviewingAssistant, "a result that arrives after the reset is not shown")
        XCTAssertEqual(session.workspace, before)
    }

    func testTryAgainWaitsForTheRequestInProgress() async throws {
        let session = boxScene()
        let assistant = controller(session) { _ in throw AssistantWorkbench.Failure("No such edge.") }
        assistant.send("Round the purple edges")
        await waitUntilIdle(assistant)
        let failed = try XCTUnwrap(assistant.messages.last)
        XCTAssertTrue(failed.failed)
        assistant.responder = { _, workspace, selection, _, _, _ in
            try? await Task.sleep(for: .milliseconds(150))
            return AssistantEngine.Turn(reply: "Body 01 is 60 × 40 × 20 mm.", bench: AssistantWorkbench(workspace: workspace, selection: selection), backend: .onDevice)
        }
        assistant.send("How big is it?")
        assistant.retry(failed)
        XCTAssertEqual(assistant.messages.count, 4, "the failed exchange stays while another request runs")
        await waitUntilIdle(assistant)
        XCTAssertEqual(assistant.messages.last?.text, "Body 01 is 60 × 40 × 20 mm.")
    }

    func testDiscardLeavesTheModelAsItWas() async throws {
        let session = boxScene()
        let before = session.workspace
        let assistant = controller(session) { try $0.shell(body: "Body 01", openFaces: ["top"], thickness: 2) }
        assistant.send("Hollow it out")
        await waitUntilIdle(assistant)
        XCTAssertTrue(session.isReviewingAssistant)
        assistant.discard()
        XCTAssertFalse(session.isReviewingAssistant)
        XCTAssertFalse(session.isEditingBlocked)
        XCTAssertEqual(session.workspace, before)
        XCTAssertEqual(session.displayWorkspace, before)
        XCTAssertEqual(assistant.messages[1].review, .discarded)
        XCTAssertFalse(session.history.canRedo, "Discard is not an undo step")
    }

    func testFollowUpRequestsBuildOnThePreviewAndKeepTogether() async throws {
        let session = boxScene()
        let before = session.workspace
        var step = 0
        let assistant = controller(session) { bench in
            step += 1
            if step == 1 { try bench.finish(.fillet, body: "Body 01", edges: "vertical", size: 3) }
            else { try bench.hole(body: "Body 01", face: "top", kind: .simple, size: "M3", depth: nil) }
        }
        assistant.send("Round the vertical edges")
        await waitUntilIdle(assistant)
        assistant.send("Now drill an M3 hole in the top")
        await waitUntilIdle(assistant)
        XCTAssertEqual(session.displayWorkspace.bodies[0].finishes.count, 1, "the second request started from the first's preview")
        XCTAssertEqual(session.displayWorkspace.bodies[0].cuts.count, 1)
        XCTAssertEqual(assistant.pendingChanges.count, 2)
        assistant.keep()
        XCTAssertEqual(assistant.messages.filter { $0.review == .kept }.count, 2)
        session.undo()
        XCTAssertEqual(session.workspace, before, "both requests' changes are one undo step")
    }

    func testFailuresAndAnswersChangeNothing() async throws {
        let session = boxScene()
        let before = session.workspace
        let failing = controller(session) { try $0.finish(.fillet, body: "Body 01", edges: "top", size: 50) }
        failing.send("Round the top 50 mm")
        await waitUntilIdle(failing)
        XCTAssertFalse(session.isReviewingAssistant)
        XCTAssertTrue(failing.messages[1].failed)
        XCTAssertTrue(failing.messages[1].text.contains("smaller"), failing.messages[1].text)
        XCTAssertEqual(session.workspace, before)

        let answering = controller(session, reply: "It is 60 × 40 × 20 mm.") { _ in }
        answering.send("How big is it?")
        await waitUntilIdle(answering)
        XCTAssertFalse(session.isReviewingAssistant)
        XCTAssertEqual(answering.messages[1].text, "It is 60 × 40 × 20 mm.")
        XCTAssertTrue(answering.messages[1].changes.isEmpty)
        XCTAssertFalse(session.isEditingBlocked)
    }

    func testFailureDetailsAndTheCloudFallbackAreShown() async throws {
        let session = boxScene()
        let failing = AssistantController(session: session)
        failing.responder = { _, _, _, _, _, _ in
            throw AssistantFailure(message: "Private Cloud Compute stopped answering.", kind: .service, details: ["Error: Test 1"])
        }
        failing.send("Round the top edges 2 mm")
        await waitUntilIdle(failing)
        XCTAssertTrue(failing.messages[1].failed)
        XCTAssertEqual(failing.messages[1].text, "Private Cloud Compute stopped answering.")
        XCTAssertEqual(failing.messages[1].details, ["Error: Test 1"])
        XCTAssertNil(failing.messages[1].fallbackNote)

        let answered = AssistantController(session: session)
        answered.responder = { _, workspace, selection, _, _, _ in
            AssistantEngine.Turn(reply: "It is 60 × 40 × 20 mm.", bench: AssistantWorkbench(workspace: workspace, selection: selection), backend: .onDevice,
                                 fallback: AssistantFailure(message: "Private Cloud Compute stopped answering.", kind: .service, details: ["Error: Test 1"]))
        }
        answered.send("How big is it?")
        await waitUntilIdle(answered)
        XCTAssertFalse(answered.messages[1].failed)
        XCTAssertEqual(answered.messages[1].text, "It is 60 × 40 × 20 mm.")
        XCTAssertNotNil(answered.messages[1].fallbackNote)
        XCTAssertEqual(answered.messages[1].details, ["Private Cloud Compute stopped answering.", "Error: Test 1"])
    }

    func testTheSelectionIsTheRequestsContext() async throws {
        let session = boxScene()
        let body = session.workspace.bodies[0]
        let solid = try SolidKernel.solid(for: body)
        let top = try XCTUnwrap((0..<solid.faceCount).first { solid.facePlane($0)?.normal.z ?? 0 > 0.99 })
        session.select(.face(FaceSelection(bodyID: body.id, face: top, plane: SketchPlane.through(solid.facePlane(top)!.origin, normal: solid.facePlane(top)!.normal),
                                           center: solid.faceCenter(top)!)))
        var seen: AssistantSelection?
        let assistant = AssistantController(session: session)
        XCTAssertEqual(assistant.selectionLabel, "Body 01 face \(top)")
        // The label is kept, not rebuilt on every redraw, and follows the selection.
        session.select(.body(body.id))
        XCTAssertEqual(assistant.selectionLabel, "Body 01")
        session.select(nil)
        XCTAssertNil(assistant.selectionLabel)
        session.select(.face(FaceSelection(bodyID: body.id, face: top, plane: SketchPlane.through(solid.facePlane(top)!.origin, normal: solid.facePlane(top)!.normal),
                                           center: solid.faceCenter(top)!)))
        XCTAssertEqual(assistant.selectionLabel, "Body 01 face \(top)")
        assistant.responder = { _, workspace, selection, _, _, _ in
            seen = selection
            var bench = AssistantWorkbench(workspace: workspace, selection: selection)
            try bench.hole(body: "selected", face: "selected", kind: .simple, size: "M3", depth: nil)
            return AssistantEngine.Turn(reply: "", bench: bench, backend: .cloud)
        }
        assistant.send("Drill an M3 hole here")
        await waitUntilIdle(assistant)
        XCTAssertEqual(seen, .face(bodyID: body.id, face: top))
        XCTAssertEqual(session.displayWorkspace.bodies[0].cuts.first?.operation, .hole)
        XCTAssertEqual(assistant.messages[1].text, "Here are the changes.")
    }

    /// Assistant edits preview first, then keep as one undo step.
    func testAssistantChangesPreviewAndKeepAsOneStep() async throws {
        let session = boxScene()
        let before = session.workspace
        let assistant = controller(session) { try $0.shell(body: "Body 01", openFaces: ["top"], thickness: 2) }
        assistant.send("Hollow it out")
        await waitUntilIdle(assistant)
        XCTAssertTrue(session.isReviewingAssistant)
        XCTAssertEqual(session.workspace, before)
        assistant.keep()
        XCTAssertFalse(session.isReviewingAssistant)
        XCTAssertFalse(session.workspace.bodies[0].cuts.isEmpty)
        XCTAssertEqual(assistant.messages.last?.review, .kept)
        session.undo()
        XCTAssertEqual(session.workspace, before)
    }

    func testTheCloudModelNeedsTheSignedEntitlement() throws {
        // Unsigned test builds have no entitlements; signed ones carry the cloud entitlement.
        let entitlements = PrivateCloudEntitlement.signedEntitlements()
        XCTAssertEqual(PrivateCloudEntitlement.isPresent, entitlements?[PrivateCloudEntitlement.key] as? Bool == true)
        if !PrivateCloudEntitlement.isPresent {
            XCTAssertEqual(AssistantEngine.unavailableReason(.cloud), "Private Cloud Compute is not available in this version of the app. Choose On device.")
            XCTAssertFalse(AssistantEngine.backends(for: .automatic).contains(.cloud), "Automatic never picks a cloud model that would stop the app")
        }
        print("Private Cloud Compute entitlement present: \(PrivateCloudEntitlement.isPresent); entitlements: \(entitlements?.keys.sorted() ?? [])")
    }

    /// Live requests through the real engine. Run with TEST_RUNNER_LIVE_ASSISTANT=1 (and
    /// TEST_RUNNER_LIVE_BACKEND=cloud, onDevice, claude, openai, or gemini); prints each request's trace.
    /// For a provider, TEST_RUNNER_LIVE_KEYS names a folder on this Mac holding a file per provider
    /// (`claude`, `openai`, `gemini`) with just its API key; the key is read from there and never
    /// printed. TEST_RUNNER_LIVE_MODEL and TEST_RUNNER_LIVE_EFFORT (low, medium, high) pick the model.
    /// `Scripts/live_assistant.sh` runs it.
    func testLiveRequests() async throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LIVE_ASSISTANT"] == "1", "Set TEST_RUNNER_LIVE_ASSISTANT=1 to run live model requests.")
        let choice = AssistantModelChoice(rawValue: environment["LIVE_BACKEND"] ?? "") ?? .cloud
        var keyFor: (AIProvider) throws -> String? = { try $0.credentials.read() }
        if let provider = choice.provider {
            if let folder = environment["LIVE_KEYS"] {
                let file = URL(fileURLWithPath: folder).appendingPathComponent(provider.rawValue)
                guard let key = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
                    throw XCTSkip("No \(provider.title) key at \(file.path).")
                }
                keyFor = { $0 == provider ? key : nil }
            }
            if let id = environment["LIVE_MODEL"], !id.isEmpty { ProviderSettings.setModel(ProviderModel(id: id, name: id), for: provider) }
            if let effort = environment["LIVE_EFFORT"].flatMap(AssistantEffort.init(rawValue:)) { ProviderSettings.setEffort(effort, for: provider) }
            print("Live \(provider.title): \(ProviderSettings.model(for: provider).id) · \(ProviderSettings.effort(for: provider).title)")
        } else if let reason = AssistantEngine.backends(for: choice).first.flatMap(AssistantEngine.unavailableReason) { throw XCTSkip(reason) }
        let requests = (environment["LIVE_REQUESTS"].flatMap { $0.isEmpty ? nil : $0.components(separatedBy: "|") }) ?? [
            "How big is it, and what is its volume?",
            "Round the vertical edges 3 mm",
            "Hollow it out with 2 mm walls, open at the top",
            "Add a round boss 12 mm across and 8 mm tall in the middle of the top",
            "Make a plate 80 by 50 mm and 5 mm thick with an M3 hole 6 mm in from each corner, next to the box",
        ]
        let session = environment["LIVE_SCENE"] == "empty" ? ModelingSession(inMemory: true) : boxScene()
        for request in requests {
            let engine = AssistantEngine(claudeKey: { try keyFor(.claude) }, providerKey: keyFor)
            if let seconds = environment["LIVE_TIMEOUT"].flatMap(Double.init) { AssistantEngine.cloudTimeout = seconds }
            engine.context.onResult = { print("      ↳ \($0.prefix(240))") }
            print("▶︎ [\(choice.rawValue)] \(request)")
            let started = Date()
            do {
                let turn = try await engine.respond(to: request, workspace: session.workspace, selection: nil, choice: choice,
                                                    onActivity: { print("  · \($0)") }, onText: { _ in })
                print("  ⟵ \(turn.reply)\n  changes: \(turn.bench.changes.joined(separator: " | "))")
                // What was built, measured, to judge the result by.
                for body in turn.bench.workspace.bodies {
                    guard let solid = try? SolidKernel.solid(for: body) else { print("  ■ \(turn.bench.bodyName(body.id)): does not build"); continue }
                    let b = solid.bounds
                    print(String(format: "  ■ %@: [%.2f, %.2f, %.2f] to [%.2f, %.2f, %.2f], %.1f mm³, %d steps%@", turn.bench.bodyName(body.id),
                                 b.min.x, b.min.y, b.min.z, b.max.x, b.max.y, b.max.z, solid.volume, body.finishes.count + body.cuts.count,
                                 solid.isValidSolid ? "" : ", not one valid solid"))
                }
                if !turn.requirements.results.isEmpty { print("  checks: \(turn.requirements.summary)") }
                print(String(format: "  %.1f s on %@", Date().timeIntervalSince(started), turn.backend.title))
            } catch {
                print("  ✗ \(error.localizedDescription) [\(error)]")
                for line in (error as? AssistantFailure)?.details ?? [] { print("    details: \(line)") }
            }
        }
    }
}
