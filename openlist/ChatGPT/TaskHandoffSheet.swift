//
//  TaskHandoffSheet.swift
//  openlist
//

import SwiftUI

enum HandoffField: Hashable {
    case heading, instructions, note, item(Int), ask, answer(Int), feedback
}

/// The task leads. The account and model are available without being steps
/// to complete. Closing review is safe because the connection owns the work.
struct TaskHandoffSheet: View {
    let taskID: UUID
    @Environment(HandoffEnvironment.self) private var env
    @Environment(\.dismiss) private var dismissSheet
    #if os(macOS)
    /// The same consent and validation back the task and the Agents page.
    var inTask: (() -> Void)?
    var commitTask: (() -> Void)?
    var usesTaskShortcuts = false
    #endif
    private func dismiss() {
        #if os(macOS)
        if let inTask { inTask(); return }
        #endif
        dismissSheet()
    }
    @Environment(\.dynamicTypeSize) private var type
    @State private var action: TaskHandoff.Action?
    @State private var alternative: HandoffPlanner.Entry?
    @State private var instructions = ""
    @State private var manual = false
    @State private var shareNote = false
    @State private var revising: UUID?
    @State private var revision: HandoffProposal?
    @State private var focusQuestion = UUID()
    @State private var showExtra: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var failure: String?
    @State private var modelFailure: ChatGPTError?
    @State private var modelLoad = UUID()
    @State private var confirmingDiscard = false
    @State private var showingRequest = false
    @State private var contentHeight: CGFloat = 390
    @FocusState private var field: HandoffField?
    #if os(macOS)
    @State private var chosenAgent: TaskHandoff.Agent?
    @State private var showingPickup = false
    private var agent: TaskHandoff.Agent { replying ? .dot : chosenAgent ?? env.defaultDraftAgent }
    private var agentAvailable: Bool { env.draftAgents.contains(agent) }
    private var needsPickup: Bool { agent == .dot && env.dotPickupMode == .manual }
    private var canSwitch: Bool { !replying && (env.draftAgents.count > 1 || !agentAvailable) }
    #else
    @Environment(\.verticalSizeClass) private var vertical
    @State private var footerHeight: CGFloat = 96
    private let agent: TaskHandoff.Agent = .chatGPT
    private var agentAvailable: Bool { connection.connected }
    private var canSwitch: Bool { false }

    // Let the actions scroll with the content when a fixed footer would
    // cover the editor, especially in landscape or with larger type.
    private var inlineActions: Bool {
        // The change field is itself in the footer. Moving it between
        // two hierarchies as it gains focus would drop the keyboard.
        (field != nil && field != .feedback) || vertical == .compact || type.isAccessibilitySize
    }

    /// A short picker, request or status belongs over its task. A result,
    /// an editor with the keyboard, or larger type can use the whole sheet.
    private var fitsTask: Bool {
        !inlineActions && (shown == nil || shown?.inProgress == true || replying)
    }

    private var handoffHeight: PresentationDetent {
        guard fitsTask else { return .large }
        return .height(ceil(contentHeight) + (showsFooter ? ceil(footerHeight) : 0) + 72)
    }
    #endif

    private var connection: ChatGPTConnection { env.chatGPT }
    private var store: Store { env.store }

    private var sampleStep: ((UUID) -> Void)? {
        #if DEBUG && os(macOS)
        (connection.storage as? HandoffSample)?.stepDot
        #else
        nil
        #endif
    }

    private var task: Block? { store.block(id: taskID) }
    private var handoff: ChatGPTConnection.Handoff? { connection.handoffs[taskID] }
    private var shown: ChatGPTConnection.Handoff? { handoff?.id == revising ? nil : handoff }
    private var entry: HandoffPlanner.Entry? {
        if let revising { return handoff?.id == revising ? alternative : nil }
        guard handoff == nil else { return nil }
        return connection.planner.entries[taskID]
    }
    private var replying: Bool {
        if case .questions = shown?.state { return true }
        return false
    }
    private var brief: HandoffProposal? {
        if case .questions(let brief) = shown?.state { return brief }
        return manual ? nil : revision ?? entry?.brief
    }
    private var reviewingResearch: Bool {
        guard let shown, case .result = shown.state else { return false }
        return shown.request.action == .research
    }

    private var checking: Bool {
        if case .checking = entry?.phase { return true }
        return false
    }

    private var dotComposer: Bool { agent == .dot && shown == nil && entry == nil && revision == nil }
    private var chosenAction: TaskHandoff.Action? {
        brief?.plan.intent.action ?? action ?? (dotComposer ? .enrich : nil)
    }
    private var choosing: Bool { shown == nil && chosenAction == nil && !checking }
    private var showsFooter: Bool { !choosing && shown?.inProgress != true }
    private var modelRequest: UUID? {
        shown == nil && chosenAction != nil && agent != .dot ? modelLoad : nil
    }

    private var title: String {
        switch shown?.state {
        case .running: shown?.request.agent.rawValue ?? "ChatGPT"
        case .questions: "My dot"
        case .result: "Review · \(shown?.request.agent.rawValue ?? "ChatGPT")"
        case .failed(.limit): "ChatGPT usage limit"
        case .failed: "Handoff stopped"
        case nil:
            if revising != nil { "New request" }
            else if let brief { brief.plan.intent.action?.name ?? "Request" }
            else { "Ask for help" }
        }
    }

    var body: some View {
        sheet
            .environment(\.calendar, env.settings.calendar)
            .foregroundStyle(HandoffStyle.ink)
            .tint(HandoffStyle.ink)
            .font(HandoffStyle.body)
            .task(id: alternative?.id) {
                guard let current = alternative, let revising, case .checking = current.phase else { return }
                do {
                    let phase = try await connection.planner.alternative(current.candidate, replacing: revising, direction: current.direction)
                    guard !Task.isCancelled, alternative?.id == current.id else { return }
                    alternative?.phase = phase
                } catch {
                    guard !Task.isCancelled, alternative?.id == current.id else { return }
                    alternative?.phase = .failed(error as? ChatGPTError ?? .interrupted)
                }
            }
            .task(id: modelRequest) {
                guard connection.connected, modelRequest != nil else { return }
                failure = nil
                modelFailure = nil
                do { try await connection.loadModels() }
                catch {
                    if !Task.isCancelled { modelFailure = error as? ChatGPTError ?? .unavailable }
                }
            }
            .onAppear {
                #if os(macOS)
                if inTask != nil { return }
                #endif
                connection.visibleTaskID = taskID
                connection.acknowledge(taskID)
            }
            .onDisappear {
                #if os(macOS)
                if inTask == nil, connection.visibleTaskID == taskID { connection.visibleTaskID = nil }
                #else
                if connection.visibleTaskID == taskID { connection.visibleTaskID = nil }
                #endif
                if revising == nil, case .noMatch = entry?.phase { connection.planner.dismiss(taskID) }
                if connection.draftSave != nil { connection.checkpoint() }
            }
            .onChange(of: brief?.id, initial: true) {
                guard brief != nil else { return }
                action = nil
                field = nil
            }
            .onChange(of: shown?.id) { showingRequest = false }
            .onChange(of: connection.active?.id) { dismiss() }
            .onChange(of: connection.enabled) { dismiss() }
            .onAppear {
                if let entry, !entry.direction.isEmpty { instructions = entry.direction }
                #if os(macOS)
                // Keep an open request addressed to the same harness, even
                // if it goes offline or Settings changes in another window.
                if chosenAgent == nil { chosenAgent = env.defaultDraftAgent }
                #endif
            }
            .onChange(of: task?.note) { shareNote = false }
            #if os(macOS)
            .modifier(NXDotPickupGuide(showing: $showingPickup))
            #endif
            .confirmationDialog("Discard this result?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                Button("Discard result", role: .destructive) {
                    if let job = handoff { connection.discard(job) }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
    }

    @ViewBuilder private var sheet: some View {
        #if os(macOS)
        if inTask != nil { taskComposer }
        else { macSheet }
        #else
        phoneSheet
        #endif
    }

    #if os(macOS)
    @ViewBuilder private var taskComposer: some View {
        if let task, connection.canDraft, store.canHandOff(task), shown == nil || replying {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: replying ? "bubble.left" : chosenAction?.symbol ?? "text.bubble")
                        .font(HandoffStyle.label)
                        .accessibilityHidden(true)
                    if dotComposer {
                        actionMenu(task)
                    } else {
                        Text(replying ? "My dot asks" : brief == nil ? "Ask for help" : "Suggested by ChatGPT")
                            .font(HandoffStyle.label)
                    }
                    Spacer()
                    if hasRequestOptions { requestOptions }
                    Button { dismiss() } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(NXIconButtonStyle())
                        .accessibilityLabel("Collapse")
                        .accessibilityIdentifier("handoff.close")
                }
                .foregroundStyle(HandoffStyle.muted)
                composer(task)
                if let failure, !choosing { Text(failure).font(HandoffStyle.meta).accessibilityIdentifier("handoff.error") }
                if chosenAction != nil { sendActions(task) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            .overlay(alignment: .top) { NXHairline(NX.border) }
            .overlay(alignment: .bottom) { NXHairline(NX.border) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("detail.composer")
        }
    }

    private var macSheet: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let job = shown, job.inProgress {
                    HandoffRunningStatus(job: job)
                } else {
                    Image(systemName: replying ? "bubble.left" : shown?.request.action.symbol ?? brief?.plan.intent.action?.symbol ?? "paperplane")
                    Text(title)
                    Spacer()
                    if let updates = shown?.conversation?.updates, !updates.isEmpty {
                        NXDotUpdates(updates: updates)
                    }
                }
                if hasRequestOptions { requestOptions }
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(NXIconButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("handoff.close")
            }
            .font(HandoffStyle.label)
            .foregroundStyle(HandoffStyle.muted)
            .padding(.leading, 24)
            .padding(.trailing, 16)
            .padding(.top, 14)
            scroll.frame(height: min(reviewingResearch || brief != nil ? 512 : 420, contentHeight))
            if showsFooter { footer }
        }
        .background(HandoffStyle.paper)
        .frame(width: reviewingResearch ? 780 : 542)
        .defaultFocus($field, .heading)
    }
    #else
    private var phoneSheet: some View {
        NavigationStack {
            scroll
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !inlineActions && showsFooter {
                        footer.onGeometryChange(for: CGFloat.self, of: \.size.height) { footerHeight = $0 }
                    }
                }
                .background(HandoffStyle.paper.ignoresSafeArea())
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("handoff.close")
                    }
                    if field != nil {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { field = nil }
                                .accessibilityIdentifier("handoff.doneTyping")
                        }
                    } else if hasRequestOptions {
                        ToolbarItem(placement: .primaryAction) { requestOptions }
                    }
                }
        }
        .presentationDetents([handoffHeight])
        .presentationDragIndicator(.visible)
    }
    #endif

    private var scroll: some View {
        ScrollViewReader { reader in
            scrollContent
                .onChange(of: showExtra) {
                    guard let index = showExtra else { return }
                    showExtra = nil
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                        reader.scrollTo(HandoffField.answer(index), anchor: .center)
                    }
                }
                .onChange(of: focusQuestion) {
                    guard let index = brief?.missing.first else { return }
                    field = nil
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                        reader.scrollTo(HandoffField.answer(index), anchor: .top)
                    }
                }
        }
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let job = shown {
                    taskTitle(job.request.title)
                    switch job.state {
                    case .running:
                        running(job)
                    case .questions(let draft):
                        if let task, store.canHandOff(task), connection.currentTask?(job.request) != false {
                            editBrief(draft, task: task)
                        } else {
                            Text("The original task changed. Start a new handoff from the task.")
                        }
                    case .result(let review):
                        if let last = job.changes.last {
                            Label(last, systemImage: "arrow.turn.down.right")
                                .font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                                .lineLimit(3)
                                .accessibilityLabel("Your change: \(last)")
                        }
                        HandoffReviewBody(review: review, request: job.request, allowsSteps: allowsSteps,
                                          listTitle: store.list(id: job.request.listID)?.displayTitle ?? "List",
                                          field: $field)
                    case .failed(let reason):
                        Text(reason.localizedDescription).accessibilityIdentifier("handoff.error")
                        if !job.request.instructions.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Your request").font(HandoffStyle.label)
                                Text(verbatim: job.request.instructions)
                                    .foregroundStyle(HandoffStyle.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(HandoffStyle.well, in: .rect(cornerRadius: 12))
                        }
                    }
                } else if let task, store.canHandOff(task), connection.canDraft {
                    taskTitle(task.text)
                    composer(task)
                    if let handoff, case .result = handoff.state {
                        Text("Sending again replaces this draft.")
                            .font(HandoffStyle.meta)
                            .foregroundStyle(HandoffStyle.muted)
                    }
                } else {
                    Text("Check that the task is still open and you’re signed in with ChatGPT in Settings.")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 20)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                contentHeight = height
            }
            #if os(iOS)
            if inlineActions && showsFooter { footer }
            #endif
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func editBrief(_ draft: HandoffProposal, task: Block) -> some View {
        HandoffBriefEditor(brief: draft, field: $field, replying: replying, taskHasNote: !task.note.isEmpty,
                           sharingNote: shareNote, reveal: { showExtra = $0 }) {
            prompt(task)
        }
    }

    @ViewBuilder private func composer(_ task: Block) -> some View {
        if let brief {
            editBrief(brief, task: task)
        } else if dotComposer {
            #if os(macOS)
            if inTask == nil { actionMenu(task) }
            #endif
            prompt(task)
        } else if let action {
            selectedAction(action)
            prompt(task)
        } else {
            if let failure { Text(failure).accessibilityIdentifier("handoff.error") }
            if let revision {
                Button { manual = false } label: {
                    Label("Back to my answers", systemImage: "arrow.uturn.backward").handoffTarget()
                }
                .handoffPress()
                .accessibilityHint(revision.ask)
            }
            start(task)
        }
    }

    private func taskTitle(_ text: String) -> some View {
        Text(verbatim: text)
            .font(HandoffStyle.title)
            .tracking(-0.4)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("handoff.title")
            #if os(macOS)
            .focusable()
            .focusEffectDisabled()
            .focused($field, equals: .heading)
            #endif
    }

    private var hasRequestOptions: Bool { shown == nil && chosenAction != nil && (brief != nil || agent != .dot) }

    private var requestOptions: some View {
        Menu {
            if brief != nil {
                Button("Choose another action", systemImage: "arrow.triangle.2.circlepath") {
                    field = nil
                    manual = true
                    action = nil
                    shareNote = false
                    modelFailure = nil
                    failure = nil
                }
                .accessibilityIdentifier("handoff.changeAction")
                if revising == nil {
                    Button("Dismiss suggestion", systemImage: "xmark.circle") {
                        connection.planner.dismiss(taskID)
                        dismiss()
                    }
                    .accessibilityIdentifier("handoff.dismissSuggestion")
                }
            }
            if agent != .dot {
                if brief != nil { Divider() }
                if let account = connection.active { Text(connection.accounts.label(account)) }
                Text("Using ChatGPT plan")
                if let model = connection.selectedModel {
                    Menu("Model · \(model.display_name)") {
                        Picker("Model", selection: Binding(get: { model.id }, set: connection.chooseModel)) {
                            ForEach(connection.models) { Text(verbatim: $0.display_name).tag($0.id) }
                        }
                        .pickerStyle(.inline)
                    }
                    .accessibilityIdentifier("handoff.model")
                }
                manageUsage
            }
        } label: {
            Image(systemName: "ellipsis")
                .frame(minWidth: HandoffStyle.hit, minHeight: HandoffStyle.hit)
                .contentShape(.rect)
        }
        #if os(macOS)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .handoffPress()
        #endif
        .accessibilityLabel("Request options")
        .accessibilityIdentifier("handoff.options")
    }

    private var direction: String { instructions.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var requestField: some View {
        TextField("What would help?", text: $instructions, axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(1...6)
            .focused($field, equals: .instructions)
            .padding(12)
            .background(HandoffStyle.well, in: .rect(cornerRadius: 12))
            .accessibilityIdentifier("handoff.request")
            #if os(macOS)
            .onAppear {
                guard inTask != nil, !usesTaskShortcuts || env.handoffs.replyRequest?.field != .request(taskID) else { return }
                // Let the task window regain the keyboard after sign-in.
                DispatchQueue.main.async { field = .instructions }
            }
            .onChange(of: env.handoffs.replyRequest, initial: true) { _, request in
                guard usesTaskShortcuts, let request, request.field == .request(taskID) else { return }
                DispatchQueue.main.async {
                    guard request.recent, env.handoffs.replyRequest == request,
                          env.workbench.inspectedTaskID == taskID, choosing || dotComposer else { return }
                    field = .instructions
                }
            }
            .onChange(of: field) { _, focus in
                if usesTaskShortcuts { env.handoffs.setWriting(focus == .instructions, in: .request(taskID)) }
            }
            .onDisappear {
                if usesTaskShortcuts { env.handoffs.setWriting(false, in: .request(taskID)) }
            }
            #endif
    }

    @ViewBuilder private func start(_ task: Block) -> some View {
        if checking {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Preparing a suggestion…").font(HandoffStyle.label)
                Spacer()
                #if os(macOS)
                if inTask != nil {
                    Button("Stop") { connection.planner.dismiss(taskID) }.handoffPress()
                }
                #endif
            }
        } else {
            switch entry?.phase {
            case .failed(let error):
                Text(error.localizedDescription).font(HandoffStyle.meta)
                if error == .limit { manageUsage.buttonStyle(HandoffPrimary()) }
            case .noMatch:
                Text("Try a more specific request.").font(HandoffStyle.meta)
            case .proposed where revision == nil:
                Button { manual = false } label: { Label("Back to suggestion", systemImage: "arrow.uturn.backward") }
                    .handoffPress()
            default: EmptyView()
            }

            let planning = entry?.brief == nil && revision == nil
            if planning {
                requestField
            }
            let stacked = type >= .xxLarge
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                 : AnyLayout(HStackLayout(spacing: 10))
            layout {
                actionMenu(task)
                if !stacked { Spacer(minLength: 0) }
                if planning {
                    Button(direction.isEmpty ? "Suggest" : "Plan with ChatGPT") {
                        suggest(task, again: entry != nil)
                    }
                    .buttonStyle(HandoffPrimary())
                    .disabled(connection.busy || direction.utf8.count > 4096)
                    .accessibilityIdentifier("handoff.suggest")
                }
            }
            if planning {
                if direction.utf8.count > 4096 {
                    Text("Shorten the request to get a suggestion.").font(HandoffStyle.meta)
                } else if sampleStep != nil {
                    Text("Offline preview").font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) { planNotice }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 4) { planNotice }
                    }
                    .font(HandoffStyle.meta)
                    .foregroundStyle(HandoffStyle.muted)
                }
            }
        }
    }

    @ViewBuilder private var planNotice: some View {
        Text(direction.isEmpty ? "Shares the title only." : "Shares the title and request.")
        HandoffPlanUsage()
    }

    private func actionMenu(_ task: Block) -> some View {
        Menu {
            ForEach(TaskHandoff.Action.allCases, id: \.self) { option in
                Button(option.name, systemImage: option.symbol) {
                    field = nil
                    modelFailure = nil
                    failure = nil
                    shareNote = false
                    action = option
                }
                .accessibilityHint(option.summary)
                .accessibilityIdentifier("handoff.\(option.identifier)")
            }
            #if os(macOS)
            if handoff == nil, env.handoffs.isOn, !env.handoffs.agents.isEmpty, env.handoffs.refusal(task) == nil {
                Divider()
                Button("Work in a project…", systemImage: "terminal") {
                    dismiss()
                    env.handoffs.choose([taskID])
                }
                .accessibilityIdentifier("handoff.project")
            }
            #endif
        } label: {
            HStack(spacing: 6) {
                Text(dotComposer ? chosenAction?.name ?? "Draft" : "Actions")
                Image(systemName: "chevron.down").font(HandoffStyle.meta)
            }
            .font(HandoffStyle.label)
            .frame(minHeight: HandoffStyle.hit)
            .contentShape(.rect)
        }
        .menuIndicator(.hidden)
        #if os(macOS)
        .menuStyle(.button)
        .handoffPress()
        #endif
        .accessibilityLabel("Choose an action")
        .accessibilityIdentifier("handoff.actions")
    }

    private func suggest(_ task: Block, again: Bool) {
        #if os(macOS)
        commitTask?()
        #endif
        let request = direction
        guard let item = store.candidate(for: task) else { return }
        failure = nil
        manual = false
        field = nil
        if revising != nil {
            alternative = .init(candidate: item, automatic: false, created: .now, phase: .checking, direction: request)
            return
        }
        if again { connection.planner.dismiss(taskID) }
        if !connection.planner.suggest(item, automatic: false, direction: request) {
            failure = "Couldn’t check this title. Keep it short and try again."
        }
    }

    private func selectedAction(_ choice: TaskHandoff.Action) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(choice.name, systemImage: choice.symbol).font(HandoffStyle.label)
                Spacer(minLength: 8)
                Button {
                    field = nil
                    action = nil
                    shareNote = false
                    failure = nil
                    modelFailure = nil
                } label: {
                    Text("Change").font(HandoffStyle.label).handoffTarget()
                }
                .handoffPress()
                .accessibilityLabel("Change action")
                .accessibilityIdentifier("handoff.changeAction")
            }
            Text(choice.summary)
                .font(HandoffStyle.body)
                .foregroundStyle(HandoffStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var extra: Binding<String> {
        guard let brief else { return $instructions }
        return Binding(get: { brief.extra }, set: { brief.extra = $0 })
    }

    private func prompt(_ task: Block) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            #if os(iOS)
            Text(brief == nil ? "Instructions (optional)" : "Anything else?").font(HandoffStyle.label)
            #endif
            VStack(alignment: .leading, spacing: 0) {
                if dotComposer {
                    requestField
                } else {
                    TextField(action?.example ?? "Add details", text: extra, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit((brief == nil ? 2 : 1)...6)
                        .focused($field, equals: .instructions)
                        .padding(14)
                        .accessibilityLabel("Instructions")
                        .accessibilityIdentifier("handoff.instructions")
                }
                if !task.note.isEmpty {
                    Divider().padding(.horizontal, 14)
                    HStack(spacing: 10) {
                        Label("Include task note", systemImage: "note.text")
                            .font(HandoffStyle.label)
                            .accessibilityHidden(true)
                        Spacer(minLength: 0)
                        Toggle("Include task note", isOn: $shareNote)
                            .labelsHidden()
                        #if os(macOS)
                            .toggleStyle(NXSwitchStyle())
                        #endif
                            .accessibilityIdentifier("handoff.note")
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: HandoffStyle.hit + 8)
                    if shareNote {
                        Text(verbatim: task.note)
                            .textSelection(.enabled)
                            .font(HandoffStyle.body)
                            .padding(.horizontal, 14)
                            .padding(.bottom, 14)
                            .accessibilityIdentifier("handoff.sharedNote")
                    }
                }
            }
            .background(HandoffStyle.well, in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(field == .instructions ? HandoffStyle.ink : HandoffStyle.edge, lineWidth: 1)
            }
        }
    }

    private func running(_ job: ChatGPTConnection.Handoff) -> some View {
        #if os(macOS)
        let pickup = ReviewSession.identifier == nil && env.dotPickupMode.canSend
            ? DotInbox(connection: connection).pickup(for: job) : nil
        #endif
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 16))
        return VStack(alignment: .leading, spacing: 12) {
            #if os(iOS)
            HandoffRunningStatus(job: job)
            #else
            if let sampleStep, !connection.dotSubscribed, job.dot != nil, DotInbox(connection: connection).current(job) {
                Button { sampleStep(job.id) } label: {
                    Label(job.dot == .claimed ? "Reply as sample dot" : "Pick up as sample dot", systemImage: "play.circle.fill")
                        .font(HandoffStyle.label).handoffTarget()
                }
                .handoffPress()
                .accessibilityIdentifier("handoff.stepDot")
            } else if pickup == .prompt {
                HStack(spacing: 12) {
                    NXDotPickup(job: job)
                    Text("Paste in your dot’s chat.")
                        .font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                }
            }
            #endif
            layout {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { showingRequest.toggle() }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: showingRequest ? "chevron.down" : "chevron.forward")
                            .font(HandoffStyle.meta.weight(.semibold))
                            .frame(width: 12)
                        Text("Request details")
                    }
                    .handoffTarget()
                }
                .accessibilityValue(showingRequest ? "Expanded" : "Collapsed")
                .accessibilityHint("Shows the original request and handoff instructions")
                .accessibilityIdentifier("handoff.details")
                #if os(macOS)
                if pickup == .retry { NXDotRetry(job: job) }
                if job.dot != nil, DotInbox(connection: connection).canUpdate(job) {
                    NXDotMessage(job: job).id(job.id)
                } else { Spacer(minLength: 0) }
                #else
                if !type.isAccessibilitySize { Spacer(minLength: 0) }
                #endif
                Button {
                    stopOrRestore(job)
                } label: {
                    Label(stopLabel(job), systemImage: "stop.circle").handoffTarget()
                }
                .accessibilityLabel(stopLabel(job) == "Stop" ? "Stop handoff" : stopLabel(job))
                .accessibilityIdentifier("handoff.stop")
            }
            .font(HandoffStyle.label)
            .foregroundStyle(HandoffStyle.muted)
            .frame(minHeight: HandoffStyle.hit)
            .handoffPress()
            if showingRequest {
                VStack(alignment: .leading, spacing: 8) {
                    if sampleStep != nil {
                        Text("Offline preview")
                    } else if job.dot != nil {
                        #if os(macOS)
                        if pickup == .details || pickup == .retry { NXDotPickup(job: job) }
                        #endif
                        Text("Keep Openlist open on this Mac for replies.")
                    } else {
                        Text("You can close this sheet. Check \(ChatGPTConnection.destinationTitle) for the result.")
                    }
                    Divider()
                    Text(job.request.action.rawValue).font(HandoffStyle.label)
                        .accessibilityIdentifier("handoff.sentAction")
                    if !job.request.instructions.isEmpty {
                        Text(verbatim: job.request.instructions)
                            .accessibilityIdentifier("handoff.sentInstructions")
                    }
                    if job.canReopenPlan, connection.currentTask?(job.request) == true {
                        Button("Stop and edit request", systemImage: "pencil") {
                            guard connection.stopAndEdit(job) else { return }
                            #if os(macOS)
                            chosenAgent = .chatGPT
                            #endif
                            shareNote = false
                            manual = false
                            showingRequest = false
                        }
                        .font(HandoffStyle.label)
                        .handoffPress()
                        .handoffTarget()
                        .disabled(connection.busy)
                        .accessibilityHint("Keeps your answers. No new request until you send again.")
                        .accessibilityIdentifier("handoff.stopAndEdit")
                    }
                    if !job.changes.isEmpty {
                        Divider()
                        Text(job.changes.joined(separator: "\n"))
                    }
                    #if os(macOS)
                    if let updates = job.conversation?.updates, !updates.isEmpty {
                        Divider()
                        NXDotUpdates.contents(updates)
                    }
                    #endif
                }
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(HandoffStyle.well, in: .rect(cornerRadius: 14))
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                if let failure {
                    Text(failure).accessibilityIdentifier("handoff.error")
                }
                if let job = shown {
                    switch job.state {
                    case .running:
                        EmptyView() // The running sheet keeps its actions next to the status.
                    case .questions:
                        if let task, store.canHandOff(task), connection.currentTask?(job.request) != false {
                            sendActions(task)
                        } else { stopReply(job) }
                    case .failed(let reason):
                        actions {
                            if job.canRestore {
                                Button("Keep previous draft") { connection.restoreDraft(job) }
                                    .accessibilityIdentifier("handoff.restoreDraft")
                            } else {
                                Button { connection.discard(job); dismiss() } label: { Text("Dismiss").handoffTarget() }
                            }
                        } primary: {
                            if reason == .limit { manageUsage }
                            else { Button("Edit request") { revise(job) }.disabled(!connection.canDraft) }
                        }
                    case let .result(review):
                        reviewActions(job, review)
                    }
                } else if checking {
                    actions {
                        Button {
                            if revising != nil { alternative = nil }
                            else { connection.planner.dismiss(taskID) }
                        } label: { Text("Choose manually").handoffTarget() }
                    } primary: {
                        Button(revising == nil ? "Keep working" : "Keep current draft") { dismiss() }
                    }
                } else if let modelFailure, !connection.dotAvailable {
                    Text(modelFailure.localizedDescription).accessibilityIdentifier("handoff.error")
                    if modelFailure == .limit { manageUsage.buttonStyle(HandoffPrimary()) }
                    else if connection.connected {
                        Button("Try again") { modelLoad = UUID() }.buttonStyle(HandoffPrimary())
                    }
                } else if let task, store.canHandOff(task), connection.canDraft {
                    sendActions(task)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 18)
        }
        .background(HandoffStyle.paper)
    }

    private func actions<Secondary: View, Primary: View>(@ViewBuilder secondary: () -> Secondary,
                                                        @ViewBuilder primary: () -> Primary) -> some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            secondary()
                .font(HandoffStyle.label)
                .handoffPress()
                .frame(minHeight: HandoffStyle.hit)
            if !type.isAccessibilitySize { Spacer(minLength: 0) }
            primary()
                .buttonStyle(HandoffPrimary())
                .keyboardShortcut(.return, modifiers: .command)
        }
    }

    private func sendActions(_ task: Block) -> some View {
        let work = task.listID.flatMap { listID in
            chosenAction.map { action in
                TaskHandoff(taskID: taskID, listID: listID, title: task.text,
                            note: shareNote && !task.note.isEmpty ? task.note : nil,
                            instructions: brief?.instructions ?? instructions, action: action, agent: agent,
                            model: agent == .dot ? "" : connection.selectedModel?.id ?? "")
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            #if os(macOS)
            HStack(spacing: 10) {
                if replying, let job = shown {
                    stopReply(job).font(HandoffStyle.label)
                    Spacer(minLength: 8)
                    if needsPickup { Text("Manual pickup").font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted) }
                    if let work, agentAvailable { payload(work) }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if canSwitch { destinations }
                            else if agent == .chatGPT && sampleStep == nil { HandoffPlanUsage().font(HandoffStyle.label) }
                            else { Text(agent.rawValue).font(HandoffStyle.label) }
                            if let work, agentAvailable { payload(work) }
                        }
                        if needsPickup, agentAvailable {
                            Text("Pick up in your dot’s chat").font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                        } else if canSwitch, agent != .dot, sampleStep == nil, agentAvailable {
                            HandoffPlanUsage().font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                        }
                    }
                    Spacer(minLength: 0)
                }
                if agent == .dot, env.dotPickupMode == .reconnect {
                    Button("Reconnect my dot…") { showingPickup = true }
                        .buttonStyle(HandoffPrimary())
                        .accessibilityIdentifier("handoff.reconnect")
                } else {
                    send(work)
                }
            }
            if work?.action == .research, agentAvailable, sampleStep == nil {
                Text("Search providers may receive queries about this task.")
                    .font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("handoff.searchNotice")
            }
            if !agentAvailable || (modelFailure != nil && agent != .dot) || !fits(work) || brief?.ask.isEmpty == true {
                sharing(work)
            }
            #else
            if work?.action == .research, sampleStep == nil {
                Text("Search providers may receive queries about this task.")
                    .font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("handoff.searchNotice")
            }
            if !agentAvailable || modelFailure != nil || !fits(work) || brief?.canSend == false || connection.selectedModel == nil {
                sharing(work)
            }
            if let work, agentAvailable, modelFailure == nil {
                let layout = type >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                            : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    HandoffPlanUsage().frame(minHeight: HandoffStyle.hit)
                    if type < .xxLarge { Spacer(minLength: 0) }
                    payload(work)
                }
                .font(HandoffStyle.meta)
                .foregroundStyle(HandoffStyle.muted)
            }
            send(work)
            #endif
        }
    }

    private func stopLabel(_ job: ChatGPTConnection.Handoff) -> String {
        job.canRestore ? "Keep draft" : "Stop"
    }

    private func stopOrRestore(_ job: ChatGPTConnection.Handoff) {
        if connection.restoreDraft(job) { return }
        connection.discard(job)
        dismiss()
    }

    private func stopReply(_ job: ChatGPTConnection.Handoff) -> some View {
        Button { stopOrRestore(job) } label: { Text(stopLabel(job)).handoffTarget() }
            .handoffPress()
            .accessibilityLabel(stopLabel(job) == "Stop" ? "Stop handoff" : stopLabel(job))
            .accessibilityIdentifier("handoff.stop")
    }

    private func payload(_ work: TaskHandoff) -> some View {
        HandoffSharingPreview(work: work, summary: disclosure, offline: sampleStep != nil)
    }

    #if os(macOS)
    private var destinations: some View {
        Menu {
            Picker("Send to", selection: Binding(get: { agent }, set: { next in
                guard env.draftAgents.contains(next) else { return }
                chosenAgent = next
                failure = nil
                modelFailure = nil
            })) {
                ForEach(env.draftAgents, id: \.self) { option in
                    let title = HandoffHarness.draft(option).title
                    if option == .dot, env.dotPickupMode == .manual {
                        Text("\(title) · Manual pickup").tag(option)
                    } else if option == .dot, env.dotPickupMode == .reconnect {
                        Text("\(title) · Reconnect").tag(option)
                    } else {
                        Text(title).tag(option)
                    }
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text(HandoffHarness.draft(agent).title)
                Image(systemName: "chevron.down").font(HandoffStyle.meta)
            }
            .font(HandoffStyle.label)
            .frame(minHeight: 26)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .handoffPress()
        .accessibilityLabel("Send to")
        .accessibilityValue(HandoffHarness.draft(agent).title)
        .accessibilityIdentifier("handoff.destination")
    }
    #endif

    private func sharing(_ work: TaskHandoff?) -> some View {
        Group {
            if !agentAvailable {
                #if os(macOS)
                Button("\(agent.rawValue) is offline. Open agent settings…") { env.handoffs.openSettings() }
                    .handoffPress()
                #else
                Text("Reconnect in Settings to continue.")
                #endif
            } else if let modelFailure, agent != .dot {
                Text(modelFailure.localizedDescription).accessibilityIdentifier("handoff.error")
                if modelFailure == .limit { manageUsage }
                else { Button("Try again") { modelLoad = UUID() } }
            } else if work != nil, !fits(work) {
                Text("Shorten the instructions or leave out the note.")
            } else if let brief, !brief.canSend {
                if brief.missing.isEmpty {
                    Text("Add a request before sending.")
                } else if brief.plan.questions.filter(\.required).count > 2 || contentHeight > 512 {
                    Button { focusQuestion = UUID() } label: {
                        Label(brief.missing.count == 1 ? "1 answer left" : "\(brief.missing.count) answers left",
                              systemImage: "arrow.up.circle").handoffTarget()
                    }
                    .handoffPress()
                    .accessibilityHint("Shows the next unanswered question")
                    .accessibilityIdentifier("handoff.nextQuestion")
                }
            } else if sampleStep != nil {
                Text("Sample reply on this Mac")
            } else if agent != .dot && connection.selectedModel == nil {
                Text("Loading models…")
            } else {
                Text(disclosure)
            }
        }
        .font(HandoffStyle.meta)
        .foregroundStyle(HandoffStyle.muted)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var disclosure: String {
        let recipient = agent == .dot ? "Your dot" : "OpenAI"
        if brief?.plan.questions.isEmpty == false {
            return shareNote ? "\(recipient) receives the title, request, answers and note." : "\(recipient) receives the title, request and answers."
        }
        return shareNote ? "\(recipient) receives the title, request and note." : "\(recipient) receives the title and request."
    }

    private var manageUsage: some View {
        Link("Manage usage", destination: ChatGPTAPI.usage)
            .accessibilityIdentifier("handoff.manageUsage")
    }

    private func fits(_ work: TaskHandoff?) -> Bool {
        guard let work, work.canSend else { return false }
        #if os(macOS)
        if replying, let thread = shown?.conversation { return thread.fits(work) }
        #endif
        return true
    }

    private var sendLabel: String {
        #if os(macOS)
        if needsPickup { return replying ? "Queue reply" : "Queue for pickup" }
        #endif
        if replying { return "Reply" }
        if agent == .dot { return "Send" }
        return chosenAction?.startLabel ?? "Send"
    }

    private func send(_ work: TaskHandoff?) -> some View {
        #if os(macOS)
        let pickup = env.dotPickupMode
        #endif
        return Button {
            #if os(macOS)
            if work?.agent == .dot, !env.dotPickupMode.allowsDelivery(shown: pickup) {
                failure = "Pickup changed. Check your dot before sending."
                return
            }
            commitTask?()
            #endif
            guard let work, brief?.canSend != false,
                  connection.send(work, replacing: replying ? shown?.id : revising, brief: brief) else {
                failure = "The task or account changed. Check this handoff before trying again."
                return
            }
            #if os(macOS)
            // Keep manual pickup within reach after a new assignment or reply.
            if inTask == nil, work.agent == .dot, !connection.dotSubscribed {
                field = nil
                failure = nil
                revising = nil
                revision = nil
                shareNote = false
                return
            }
            #endif
            dismiss()
        } label: {
            HStack(spacing: 8) {
                Text(sendLabel)
                Image(systemName: "arrow.up.right")
            }
        }
        .buttonStyle(HandoffPrimary())
        #if os(macOS)
        // Command-Return in the inspector belongs to task completion.
        .keyboardShortcut(inTask == nil ? KeyboardShortcut(.return, modifiers: .command) : nil)
        #else
        .keyboardShortcut(.return, modifiers: .command)
        #endif
        .disabled(!agentAvailable || !fits(work) || brief?.canSend == false || connection.busy ||
                  agent != .dot && connection.selectedModel == nil)
        .accessibilityLabel(sendLabel)
        .accessibilityHint(replying ? "Reply to my dot" : "Send to \(agent.rawValue)")
        .accessibilityIdentifier("handoff.send")
    }

    private var allowsSteps: Bool { task.map(store.canAddHandoffSteps) == true }

    private func reviewActions(_ job: ChatGPTConnection.Handoff, _ review: HandoffReview) -> some View {
        let edit = HandoffEdit(request: job.request, result: review.result,
                               placement: review.asTasks || !allowsSteps ? .list : .steps, excluded: review.excluded)
        let conflict = store.handoffConflict(edit)
        return VStack(alignment: .leading, spacing: 10) {
            if let conflict { Text(conflict).font(HandoffStyle.meta).accessibilityIdentifier("handoff.conflict") }
            if job.request.agent == .chatGPT, connection.connected, connection.currentTask?(job.request) == true {
                HandoffRefinement(connection: connection, job: job, review: review, field: $field)
                    .id(job.id)
            }
            actions {
                Menu {
                    if job.canRestore {
                        Button("Restore previous draft", systemImage: "arrow.uturn.backward") {
                            connection.restoreDraft(job)
                        }
                        .accessibilityIdentifier("handoff.restoreDraft")
                    }
                    Button("New request…", systemImage: "plus") { revise(job, startFresh: true) }
                        .disabled(task.map(store.canHandOff) != true)
                        .accessibilityIdentifier("handoff.newRequest")
                    Button("Edit request…", systemImage: "pencil") { revise(job) }
                        .disabled(task.map(store.canHandOff) != true)
                    Button("Discard result…", systemImage: "trash", role: .destructive) { confirmingDiscard = true }
                        .accessibilityIdentifier("handoff.discard")
                } label: {
                    Label("More", systemImage: "ellipsis.circle").handoffTarget()
                }
                #if os(macOS)
                .menuStyle(.button)
                .menuIndicator(.hidden)
                #endif
                .accessibilityIdentifier("handoff.more")
                #if os(macOS)
                if job.dot != nil, DotInbox(connection: connection).canUpdate(job) {
                    NXDotMessage(job: job).id(job.id)
                }
                #endif
            } primary: {
                Button(edit.button) {
                    guard edit.save(for: job, in: env) else {
                        failure = "Couldn’t save this result. Check the task and try again."
                        return
                    }
                    dismiss()
                }
                .disabled(conflict != nil || connection.busy)
                .accessibilityIdentifier("handoff.apply")
            }
        }
    }

    private func revise(_ job: ChatGPTConnection.Handoff, startFresh: Bool = false) {
        shareNote = false
        field = nil
        if !startFresh, let original = job.sentBrief, original.title == task?.text, original.list == task?.listID {
            revision = try? original.restored()
        }
        action = startFresh || revision != nil ? nil : job.request.action
        instructions = action == nil ? "" : job.request.instructions
        #if os(macOS)
        chosenAgent = startFresh ? env.defaultDraftAgent : job.request.agent
        #endif
        failure = nil
        revising = job.id
        modelLoad = UUID()
    }
}
