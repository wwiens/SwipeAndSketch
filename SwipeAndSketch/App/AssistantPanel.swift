import SwiftUI
import Combine

private let ink = Color("ss-ink")
private let muted = Color("ss-muted")
private let violet = Color("ss-violet")
private let paper = Color("ss-paper")
private let hairline = Color("ss-border")
private let white = Color("ss-white")
private let lavender = Color("ss-lavender")

/// The AI assistant: a conversation panel at the right edge (the Items list's counterpart on the
/// left), like the assistant panels of desktop CAD tools, so the canvas stays in view. Requests
/// can be typed, dictated, or written with Apple Pencil (Scribble). Changes preview on the canvas
/// and are kept or discarded from the bar that replaces the dock.
struct AssistantPanel: View {
    @ObservedObject var assistant: AssistantController
    /// Not observed: the panel follows the controller, so it does not redraw with every change to
    /// the model (each frame of a drag).
    let session: ModelingSession
    /// Bumped to put the cursor in the field (the Assistant tile with something selected).
    var focusRequest: Int
    var onRecipeHelp: () -> Void = {}
    var close: () -> Void
    @FocusState private var fieldFocused: Bool
    @State private var showSettings = false
    @State private var showGuide = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(hairline.opacity(0.6))
            conversation
            composer
        }
        .background(white, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(hairline.opacity(0.6)))
        .compositingGroup()
        .shadow(color: .black.opacity(0.08), radius: 10, y: 2)
        .onChange(of: focusRequest) { fieldFocused = true }
        // Once a request is sent, the keyboard goes away so the canvas (and Keep / Discard) show.
        .onChange(of: assistant.isWorking) { if assistant.isWorking { fieldFocused = false } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.panel")
        .onAppear {
            assistant.refreshModelStatus()
            // The guide shows itself once, the first time the panel opens, after the panel has slid in.
            if AssistantModelGuide.showsOnOpen() {
                UserDefaults.standard.set(true, forKey: AssistantModelGuide.shownKey)
                Task { try? await Task.sleep(for: .milliseconds(400)); showGuide = true }
            }
        }
        .sheet(isPresented: $showSettings) { AssistantSettingsView(session: session) { showSettings = false } }
    }

    private var header: some View {
        HStack(spacing: 6) {
            SSIconGlyph(icon: .assistant, size: 24, color: violet)
            Text("Assistant").font(.system(size: 17, weight: .semibold)).foregroundStyle(ink).lineLimit(1).layoutPriority(-1)
            Spacer(minLength: 2)
            Menu {
                ForEach(AssistantModelChoice.offered) { choice in
                    Button(choice.title) { assistant.choice = choice }
                }
                Section {
                    Text(modelNote)
                    Button("Which Model Should I Use?") { showGuide = true }.accessibilityIdentifier("assistant.modelGuide.open")
                    Button("Settings…") { showSettings = true }.accessibilityIdentifier("assistant.settings")
                    Button("Box with Slip-On Lid Help", action: onRecipeHelp).accessibilityIdentifier("assistant.recipe.help")
                }
            } label: {
                HStack(spacing: 4) {
                    Circle().fill(assistant.modelStatus.available ? Color("ss-lime") : Color("ss-coral"))
                        .overlay(Circle().stroke(ink.opacity(0.35), lineWidth: 0.5)).frame(width: 8, height: 8)
                    Text(assistant.modelStatus.available ? assistant.modelStatus.title : "Unavailable")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(ink).lineLimit(1)
                }
                .padding(.horizontal, 9).frame(height: 30)
                .background(Color("ss-neutral"), in: Capsule())
                .fixedSize()
            }
            .accessibilityLabel("Model")
            .accessibilityValue(assistant.modelStatus.title)
            .accessibilityIdentifier("assistant.model")
            .disabled(assistant.isWorking)
            .popover(isPresented: $showGuide, arrowEdge: .top) {
                AssistantModelGuide(current: assistant.choice,
                                    choose: { assistant.choice = $0; showGuide = false },
                                    openSettings: {
                                        // Settings opens once the popover is gone; presenting both at once drops the sheet.
                                        showGuide = false
                                        Task { try? await Task.sleep(for: .milliseconds(350)); showSettings = true }
                                    },
                                    close: { showGuide = false })
                    .presentationCompactAdaptation(.popover)
            }
            Button { assistant.newConversation() } label: {
                SSIconGlyph(icon: .newProject, size: 22, color: ink).frame(width: 34, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(assistant.isWorking || assistant.messages.isEmpty)
            .opacity(assistant.isWorking || assistant.messages.isEmpty ? 0.35 : 1)
            .accessibilityLabel("New conversation").accessibilityIdentifier("assistant.new")
            Button(action: close) {
                SSIconGlyph(icon: .exit, size: 20, color: ink).frame(width: 34, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Close assistant").accessibilityIdentifier("assistant.close")
        }
        .padding(.leading, 14).padding(.trailing, 6).frame(height: 52)
    }

    private var modelNote: String {
        switch assistant.choice {
        case .automatic: "Uses Private Cloud Compute when it can, and the on-device model otherwise."
        case .cloud: "Apple's larger model on Private Cloud Compute. Your model data is not stored."
        case .onDevice: "Runs on this iPad, offline. Best for one or two changes at a time."
        case .claude, .openAI, .gemini: Self.providerNote(assistant.choice.provider!)
        }
    }

    private static func providerNote(_ provider: AIProvider) -> String {
        "\(ProviderSettings.model(for: provider).name) at \(ProviderSettings.effort(for: provider).title) effort. Sends requests and model details to \(provider.company) using your API key. API charges apply."
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if assistant.messages.isEmpty { emptyState }
                    ForEach(assistant.messages) { message in
                        MessageView(message: message, canReview: !assistant.isWorking, keepTitle: "Keep",
                                    retry: { assistant.retry(message) },
                                    keep: { assistant.keep() }, discard: { assistant.discard() }).id(message.id)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(14)
            }
            .scrollDismissesKeyboard(.interactively)
            // A new message scrolls smoothly; text streaming into the last one follows it without an
            // animation for each update.
            .onChange(of: assistant.messages.count) { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: assistant.messages.last) { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Describe a part or a change, or ask about your model. Changes appear on the canvas for you to keep or discard.")
                .font(.system(size: 14)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            ForEach(assistant.suggestions, id: \.self) { suggestion in
                Button { assistant.send(suggestion) } label: {
                    Text(suggestion).font(.system(size: 14)).foregroundStyle(ink).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Color("ss-neutral"), in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!assistant.modelStatus.available)
                .accessibilityIdentifier("assistant.suggestion")
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let label = assistant.selectionLabel {
                // What "this" and "it" refer to: the selection when the request was typed.
                HStack(spacing: 5) {
                    SSIconGlyph(icon: .select, size: 16, color: violet)
                    Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(ink).lineLimit(1)
                }
                .padding(.horizontal, 8).frame(height: 26)
                .background(lavender, in: Capsule())
                .accessibilityIdentifier("assistant.selection")
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(assistant.isReviewing ? "Refine the changes, or ask…" : "Describe a change or ask…", text: $assistant.draft, axis: .vertical)
                    .font(.system(size: 15)).foregroundStyle(ink)
                    .lineLimit(1...5)
                    .focused($fieldFocused)
                    .submitLabel(.send)
                    .onSubmit { assistant.send() }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(Color("ss-neutral"), in: RoundedRectangle(cornerRadius: 12))
                    .disabled(!assistant.modelStatus.available)
                    .accessibilityIdentifier("assistant.input")
                if assistant.isWorking {
                    Button { assistant.stop() } label: { SSIconTile(icon: .stop) }
                        .buttonStyle(.plain).accessibilityLabel("Stop").accessibilityIdentifier("assistant.stop")
                } else {
                    let empty = assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button { assistant.send() } label: { SSIconTile(icon: .send, selected: !empty, enabled: !empty) }
                        .buttonStyle(.plain).disabled(empty || !assistant.modelStatus.available)
                        .accessibilityLabel("Send").accessibilityIdentifier("assistant.send")
                }
            }
            if !assistant.modelStatus.available {
                Text(assistant.modelStatus.title).font(.system(size: 12)).foregroundStyle(Color("ss-coral"))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
    }
}

/// One request or reply. A reply lists the changes the tools actually made, and their review state.
private struct MessageView: View {
    let message: AssistantController.Message
    var canReview: Bool
    var keepTitle = "Keep"
    var retry: () -> Void
    var keep: () -> Void
    var discard: () -> Void

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 36)
                Text(message.text).font(.system(size: 15)).foregroundStyle(ink)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(lavender, in: RoundedRectangle(cornerRadius: 12))
                    .textSelection(.enabled)
            }
            .accessibilityIdentifier("assistant.request")
        case .assistant:
            VStack(alignment: .leading, spacing: 8) {
                if message.isWorking {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(message.activity ?? "Thinking").font(.system(size: 13)).foregroundStyle(muted).lineLimit(2)
                    }
                    .accessibilityIdentifier("assistant.working")
                }
                if !message.text.isEmpty {
                    Text(message.text).font(.system(size: 15)).foregroundStyle(message.failed ? Color("ss-coral") : ink)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        .accessibilityIdentifier("assistant.reply")
                }
                if !message.changes.isEmpty { changeCard }
                if let report = message.requirements { requirementCard(report) }
                if let note = message.fallbackNote {
                    Text(note).font(.system(size: 12)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("assistant.fallback")
                }
                HStack(spacing: 10) {
                    if let backend = message.backend {
                        Text(backend.shortTitle).font(.system(size: 11)).foregroundStyle(muted)
                    }
                    if message.failed {
                        Button("Try again", action: retry).font(.system(size: 13, weight: .medium)).disabled(!canReview).accessibilityIdentifier("assistant.retry")
                    }
                    if !message.details.isEmpty {
                        Button(showDetails ? "Hide Details" : "Details") { showDetails.toggle() }
                            .font(.system(size: 13, weight: .medium)).accessibilityIdentifier("assistant.details.toggle")
                    }
                }
                if showDetails && !message.details.isEmpty { detailsCard }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @State private var showDetails = false

    /// What the service reported, to copy into a bug report or compare with a later failure.
    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message.details.joined(separator: "\n"))
                .font(.system(size: 12, design: .monospaced)).foregroundStyle(ink)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Button("Copy") { UIPasteboard.general.string = message.details.joined(separator: "\n") }
                .font(.system(size: 13, weight: .medium)).accessibilityIdentifier("assistant.details.copy")
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color("ss-neutral"), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain).accessibilityIdentifier("assistant.details")
    }

    private var changeCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(status.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(status.color)
                Spacer()
            }
            ForEach(Array(message.changes.enumerated()), id: \.offset) { _, change in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle().fill(muted).frame(width: 4, height: 4).offset(y: -3)
                    Text(change).font(.system(size: 13)).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
                }
            }
            if message.review == .pending {
                // The same choice as the bar in place of the dock, within reach of the conversation.
                HStack(spacing: 8) {
                    Button(action: discard) {
                        Text("Discard").font(.system(size: 14, weight: .medium)).foregroundStyle(ink)
                            .padding(.horizontal, 14).frame(height: 34).background(white, in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("assistant.card.discard")
                    Button(action: keep) {
                        Text(keepTitle).font(.system(size: 14, weight: .semibold)).foregroundStyle(paper)
                            .padding(.horizontal, 16).frame(height: 34).background(violet, in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("assistant.card.keep")
                }
                .disabled(!canReview).opacity(canReview ? 1 : 0.4)
                .padding(.top, 4)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(message.review == .pending ? Color("ss-limeSoft") : Color("ss-neutral"), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(hairline.opacity(0.6)))
        .opacity(message.review == .discarded ? 0.6 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.changes")
    }

    private func requirementCard(_ report: AssistantRequirementReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Requirement checks for this reply").font(.system(size: 12, weight: .semibold)).foregroundStyle(ink)
            Text(report.summary).font(.system(size: 12, weight: .medium))
                .foregroundStyle(report.hasUnmet ? Color("ss-coral") : muted)
                .accessibilityIdentifier("assistant.requirements.summary")
            ForEach(Array(report.results.enumerated()), id: \.offset) { _, result in
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(result.status == .passed ? "Passed" : result.status == .unmet ? "Unmet" : "Not checked")\(result.target.map { " · " + $0 } ?? ""): \(result.quote)")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(ink)
                    Text(result.detail).font(.system(size: 12)).foregroundStyle(muted)
                }
            }
            Text(report.results.isEmpty ? "Review the preview; no requirement checklist was recorded." : "Measured when this reply finished. " + AssistantRequirementReport.scope)
                .font(.system(size: 11)).foregroundStyle(muted)
        }
        .fixedSize(horizontal: false, vertical: true).padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color("ss-neutral"), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain).accessibilityIdentifier("assistant.requirements")
    }

    private var status: (title: String, color: Color) {
        switch message.review {
        case .pending: ("PREVIEW ON THE CANVAS", ink)
        case .kept: ("KEPT", muted)
        case .discarded: ("DISCARDED", muted)
        case .none: ("CHANGES", muted)
        }
    }
}

/// How far the software keyboard covers the bottom of the screen, so the panel's field stays above it.
@MainActor final class KeyboardInset: ObservableObject {
    @Published private(set) var height: CGFloat = 0
    private var subscription: AnyCancellable?

    init() {
        let center = NotificationCenter.default
        subscription = center.publisher(for: UIResponder.keyboardWillChangeFrameNotification)
            .merge(with: center.publisher(for: UIResponder.keyboardWillHideNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                let frame = note.name == UIResponder.keyboardWillHideNotification ? .zero
                    : (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
                // Keyboard notifications carry the screen the keyboard is on.
                let screen = (note.object as? UIScreen)?.bounds ?? frame
                MainActor.assumeIsolated {
                    self?.height = frame == .zero || frame.minY >= screen.maxY ? 0 : max(0, screen.maxY - frame.minY)
                }
            }
    }
}

/// "Which Model Should I Use?" (user request, November 30, 2026): a small card from the model menu,
/// shown once by itself the first time the panel opens, that says what each choice is good for,
/// what it costs, and where requests go, and lets the user pick one. Apple's models are free and
/// need no key but manage only small changes; Claude, OpenAI, and Gemini design whole parts and
/// bill the user's own API account.
struct AssistantModelGuide: View {
    var current: AssistantModelChoice
    var choose: (AssistantModelChoice) -> Void
    var openSettings: () -> Void
    var close: () -> Void

    /// Set once the guide has been shown by itself.
    static let shownKey = "assistant.modelGuideShown"

    /// Whether the panel should show the guide as it opens: once, and never in tests unless asked.
    static func showsOnOpen(defaults: UserDefaults = .standard, arguments: [String] = ProcessInfo.processInfo.arguments,
                            environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        if arguments.contains("--ui-testing-model-guide") { return !defaults.bool(forKey: shownKey) }
        if arguments.contains(where: { $0.hasPrefix("--ui-testing") }) || environment["XCTestConfigurationFilePath"] != nil { return false }
        return !defaults.bool(forKey: shownKey)
    }

    static let intro = "Apple's models are free and need no account. Claude, OpenAI, and Gemini use your own API key and are much better at designing parts."

    /// What a choice is for, in a sentence or two.
    static func summary(_ choice: AssistantModelChoice) -> String {
        switch choice {
        case .automatic: "Start here. Uses Private Cloud Compute when it can, and the on-device model otherwise. Free."
        case .cloud: "Apple's larger model, run on Apple's servers; your model data is not stored. Good for questions and a few simple changes. Free, within Apple's usage limit."
        case .onDevice: "Runs on this iPad, even offline, and nothing leaves it. Best for one or two simple changes at a time, like a fillet or a hole. Free."
        case .claude: "Designs whole parts and multi-step changes: it plans the part, measures the result, and corrects it. Sends requests to Anthropic; billed to your API account."
        case .openAI: "Designs whole parts and multi-step changes, like Claude. Sends requests to OpenAI; billed to your API account."
        case .gemini: "Designs whole parts and multi-step changes, like Claude. Sends requests to Google; billed to your API account, and Google's free tier may use what is sent."
        }
    }

    static let tips = [
        "Each company's largest model (such as Claude Opus) handles harder parts but is slower and costs more; a smaller, faster one (such as Claude Haiku) is fine for quick edits and questions.",
        "Effort: High for new parts and bigger changes, Low or Medium for small edits. Set both in Settings ▸ AI Providers.",
        "A Claude, ChatGPT, or Gemini chat subscription does not cover API usage; each company bills its API separately."
    ]

    private var apple: [AssistantModelChoice] { [.automatic, .cloud, .onDevice] }
    private var providers: [AssistantModelChoice] { AssistantModelChoice.offered.filter { $0.provider != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Which Model Should I Use?").font(.system(size: 17, weight: .semibold)).foregroundStyle(ink)
                Spacer()
                Button("Done", action: close).font(.system(size: 15, weight: .semibold)).foregroundStyle(violet)
                    .accessibilityIdentifier("assistant.modelGuide.done")
            }
            .padding(.horizontal, 16).frame(height: 50)
            Divider().overlay(hairline.opacity(0.6))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(Self.intro).font(.system(size: 14)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                    group("APPLE · FREE, NO KEY", apple)
                    group("YOUR OWN API KEY · BILLED BY THE COMPANY", providers)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("CHOOSING A MODEL AND EFFORT").font(.system(size: 11, weight: .semibold)).foregroundStyle(muted)
                        ForEach(Self.tips, id: \.self) { tip in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("•").foregroundStyle(muted)
                                Text(tip).fixedSize(horizontal: false, vertical: true)
                            }
                            .font(.system(size: 13)).foregroundStyle(ink)
                        }
                    }
                    Button("Open Settings", action: openSettings).font(.system(size: 15, weight: .medium)).foregroundStyle(violet)
                        .accessibilityIdentifier("assistant.modelGuide.settings")
                }
                .padding(16)
            }
        }
        .frame(width: 400).frame(maxHeight: 820)
        .background(white)
        .preferredColorScheme(.light)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.modelGuide")
    }

    private func group(_ title: String, _ choices: [AssistantModelChoice]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(muted)
            ForEach(choices) { choice in row(choice) }
        }
    }

    private func row(_ choice: AssistantModelChoice) -> some View {
        let reason = Self.unavailableReason(choice)
        let needsKey = choice.provider != nil && reason != nil
        return Button {
            if needsKey { openSettings() } else { choose(choice) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(Self.name(choice)).font(.system(size: 15, weight: .semibold)).foregroundStyle(ink)
                    if choice == current {
                        Text("IN USE").font(.system(size: 10, weight: .bold)).foregroundStyle(violet)
                            .padding(.horizontal, 6).frame(height: 18).background(lavender, in: Capsule())
                    }
                    Spacer()
                    if needsKey { Text("Add Key…").font(.system(size: 13, weight: .medium)).foregroundStyle(violet) }
                }
                Text(Self.summary(choice)).font(.system(size: 13)).foregroundStyle(ink).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let reason, !needsKey {
                    Text(reason).font(.system(size: 12)).foregroundStyle(Color("ss-coral")).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(choice == current ? lavender.opacity(0.45) : Color("ss-neutral"), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // An Apple model this iPad can't use can't be chosen; a provider without a key goes to Settings.
        .disabled(reason != nil && !needsKey)
        .accessibilityIdentifier("assistant.modelGuide.\(choice.rawValue)")
    }

    /// The provider's name alone ("Claude"), not the chosen model, which the badge already shows.
    static func name(_ choice: AssistantModelChoice) -> String { choice.provider?.title ?? choice.title }

    /// Why a choice can't be used on this iPad right now, or nil.
    static func unavailableReason(_ choice: AssistantModelChoice) -> String? {
        let backends: [AssistantBackend] = switch choice {
        case .automatic: [.cloud, .onDevice]
        case .cloud: [.cloud]
        case .onDevice: [.onDevice]
        case .claude, .openAI, .gemini: [choice.provider!.backend]
        }
        let reasons = backends.map(AssistantEngine.unavailableReason)
        return reasons.contains(where: { $0 == nil }) ? nil : reasons.last ?? nil
    }
}
