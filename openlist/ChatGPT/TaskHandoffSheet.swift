//
//  TaskHandoffSheet.swift
//  openlist
//

import SwiftUI

enum HandoffField: Hashable {
    case heading, instructions, note, item(Int), ask, answer(Int)
}

/// The task leads. The account and model are available without being steps
/// to complete. Closing review is safe because the connection owns the work.
struct TaskHandoffSheet: View {
    let taskID: UUID
    #if os(macOS)
    @Environment(AppEnvironment.self) private var env
    #else
    @Environment(PhoneEnvironment.self) private var env
    #endif
    @Environment(\.dismiss) private var dismiss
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
    private var agent: TaskHandoff.Agent { replying ? .dot : chosenAgent ?? env.defaultDraftAgent }
    private var agentAvailable: Bool { env.draftAgents.contains(agent) }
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
        field != nil || vertical == .compact || type.isAccessibilitySize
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

    private var chosenAction: TaskHandoff.Action? { brief?.plan.intent.action ?? action }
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
            else { "Hand off" }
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
                    let phase = try await connection.planner.alternative(current.candidate, replacing: revising)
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
                connection.visibleTaskID = taskID
                connection.acknowledge(taskID)
            }
            .onDisappear {
                if connection.visibleTaskID == taskID { connection.visibleTaskID = nil }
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
            #if os(macOS)
            .onAppear {
                // Keep an open request addressed to the same harness, even
                // if it goes offline or Settings changes in another window.
                if chosenAgent == nil { chosenAgent = env.defaultDraftAgent }
            }
            #endif
            .onChange(of: task?.note) { shareNote = false }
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
        .frame(width: 542)
        .defaultFocus($field, .heading)
        #else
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
        #endif
    }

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
                            HandoffBriefEditor(brief: draft, field: $field, replying: true, taskHasNote: !task.note.isEmpty, sharingNote: shareNote) {
                                prompt(task)
                            }
                        } else {
                            Text("The original task changed. Start a new handoff from the task.")
                        }
                    case .result(let review):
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
                } else if let task, store.canHandOff(task), connection.connected {
                    taskTitle(task.text)
                    if let brief {
                        HandoffBriefEditor(brief: brief, field: $field, taskHasNote: !task.note.isEmpty,
                                           sharingNote: shareNote, reveal: { showExtra = $0 }) {
                            prompt(task)
                        }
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
                        } else { suggestion(task) }
                        if !checking {
                            choices
                            #if os(macOS)
                            if handoff == nil, env.handoffs.isOn, !env.handoffs.agents.isEmpty, env.handoffs.refusal(task) == nil {
                                codingChoice
                            }
                            #endif
                        }
                    }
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

    @ViewBuilder private func suggestion(_ task: Block) -> some View {
        switch entry?.phase {
        case .proposed:
            Button { manual = false } label: { Label("Back to suggestion", systemImage: "arrow.uturn.backward").handoffTarget() }
                .handoffPress()
        case .checking:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Looking for a useful handoff…").font(HandoffStyle.label)
            }
            Text(revising == nil ? "ChatGPT is checking the title. You can close this and come back in \(ChatGPTConnection.destinationTitle)."
                 : "ChatGPT is checking the title. Close this to keep your current draft.")
                .font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
        case .noMatch:
            Text("This may be easier to do yourself. You can still ask for help below.")
                .font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
        case .failed(let reason):
            Text(reason.localizedDescription).font(HandoffStyle.meta)
            if reason == .limit { manageUsage }
            else { suggestButton(task, again: true) }
        case nil: suggestButton(task)
        }
    }

    private func suggestButton(_ task: Block, again: Bool = false) -> some View {
        Button {
            guard let item = store.candidate(for: task) else { return }
            failure = nil
            manual = false
            field = nil
            if revising != nil {
                alternative = .init(candidate: item, automatic: false, created: .now, phase: .checking)
                return
            }
            if again { connection.planner.dismiss(taskID) }
            if !connection.planner.suggest(item, automatic: false) {
                failure = "Couldn’t check this title. Keep it short and try again."
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "text.magnifyingglass")
                    .font(.title3.weight(.medium))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(again ? "Try another suggestion" : "Suggest a handoff").font(HandoffStyle.label)
                    Text("Checks the title with your ChatGPT plan.")
                        .font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(HandoffStyle.meta)
            }
            .frame(minHeight: HandoffStyle.hit)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(HandoffStyle.well, in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .handoffPress()
        .disabled(connection.busy)
        .accessibilityIdentifier("handoff.suggest")
    }

    /// Do not assume the user wants a checklist. Until an action is chosen,
    /// the task title and possible outcomes are the only decisions on screen.
    private var choices: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: type >= .xxLarge ? 1 : 2)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Choose what you want back")
                .font(HandoffStyle.label)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach([TaskHandoff.Action.research, .checklist, .enrich, .code], id: \.self) { choice in
                    Button {
                        failure = nil
                        modelFailure = nil
                        action = choice
                        shareNote = false
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(choice.name, systemImage: choice.symbol)
                                .font(HandoffStyle.label)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: HandoffStyle.hit + 14, maxHeight: .infinity, alignment: .leading)
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(HandoffStyle.edge) }
                        .contentShape(.rect(cornerRadius: 14))
                    }
                    .handoffPress()
                    .accessibilityLabel(choice.name)
                    .accessibilityHint(choice.summary)
                    .accessibilityIdentifier("handoff.\(choice.identifier)")
                }
            }
        }
    }

    #if os(macOS)
    private var codingChoice: some View {
        Button {
            dismiss()
            env.handoffs.choose([taskID])
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "terminal").font(.title3).frame(width: 26)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Work in a project").font(HandoffStyle.label)
                    Text("Choose an agent and folder.")
                        .font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.forward").foregroundStyle(HandoffStyle.muted)
            }
            .multilineTextAlignment(.leading).padding(14)
            .background(HandoffStyle.well, in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .handoffPress()
        .accessibilityIdentifier("handoff.project")
    }
    #endif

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
            Text(brief == nil ? "Instructions (optional)" : "Anything else?").font(HandoffStyle.label)
            VStack(alignment: .leading, spacing: 0) {
                TextField(action?.example ?? "Add a preference or constraint", text: extra, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit((brief == nil ? 2 : 1)...6)
                    .focused($field, equals: .instructions)
                    .padding(14)
                    .accessibilityLabel("Instructions")
                    .accessibilityIdentifier("handoff.instructions")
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
        let pickup = ReviewSession.identifier == nil ? DotInbox(connection: connection).pickup(for: job) : nil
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
                if job.dot == .retry, connection.dotSubscribed {
                    Button("Notify again") { connection.notifyAgain(job) }
                        .accessibilityIdentifier("handoff.retryDot")
                }
                #if os(macOS)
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
                        if pickup == .details { NXDotPickup(job: job) }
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
                            Button { connection.discard(job); dismiss() } label: { Text("Dismiss").handoffTarget() }
                        } primary: {
                            if reason == .limit { manageUsage }
                            else { Button("Edit request") { revise(job) }.disabled(!connection.connected) }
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
                } else if let task, store.canHandOff(task), connection.connected {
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
            if brief?.plan.intent == .research, sampleStep == nil {
                Text("Search providers may receive queries about this task.")
                    .font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("handoff.searchNotice")
            }
            #if os(macOS)
            HStack(alignment: .center, spacing: 12) {
                if replying, let job = shown { stopReply(job) }
                VStack(alignment: .leading, spacing: 3) {
                    if canSwitch { destinations }
                    sharing(work)
                }
                Spacer(minLength: 0)
                send(work)
            }
            #else
            sharing(work)
            send(work)
            #endif
        }
    }

    private func stopLabel(_ job: ChatGPTConnection.Handoff) -> String {
        #if os(macOS)
        if job.conversation?.previous != nil { return "Keep draft" }
        #endif
        return "Stop"
    }

    private func stopOrRestore(_ job: ChatGPTConnection.Handoff) {
        #if os(macOS)
        if DotInbox(connection: connection).restorePrevious(job) { return }
        #endif
        connection.discard(job)
        dismiss()
    }

    private func stopReply(_ job: ChatGPTConnection.Handoff) -> some View {
        Button { stopOrRestore(job) } label: { Text(stopLabel(job)).handoffTarget() }
            .handoffPress()
            .accessibilityLabel(stopLabel(job) == "Stop" ? "Stop handoff" : stopLabel(job))
            .accessibilityIdentifier("handoff.stop")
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
                    Text(HandoffHarness.draft(option).title).tag(option)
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
                Text("Reconnect in Settings to continue.")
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

    private func send(_ work: TaskHandoff?) -> some View {
        Button {
            guard let work, brief?.canSend != false,
                  connection.send(work, replacing: replying ? shown?.id : revising, brief: brief) else {
                failure = "The task or account changed. Check this handoff before trying again."
                return
            }
            #if os(macOS)
            // Keep manual pickup within reach after a new assignment or reply.
            if work.agent == .dot, !connection.dotSubscribed {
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
                Text(replying ? "Reply" : canSwitch ? "Send" : "Send to \(agent.rawValue)")
                Image(systemName: "arrow.up.right")
            }
        }
        .buttonStyle(HandoffPrimary())
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!agentAvailable || !fits(work) || brief?.canSend == false || connection.busy ||
                  agent != .dot && connection.selectedModel == nil)
        .accessibilityLabel(replying ? "Reply to my dot" : "Send to \(agent.rawValue)")
        .accessibilityIdentifier("handoff.send")
    }

    private var allowsSteps: Bool { task.map(store.canAddHandoffSteps) == true }

    private func reviewActions(_ job: ChatGPTConnection.Handoff, _ review: HandoffReview) -> some View {
        let edit = HandoffEdit(request: job.request, result: review.result,
                               placement: review.asTasks || !allowsSteps ? .list : .steps, excluded: review.excluded)
        let conflict = store.handoffConflict(edit)
        return VStack(alignment: .leading, spacing: 10) {
            if let conflict { Text(conflict).font(HandoffStyle.meta).accessibilityIdentifier("handoff.conflict") }
            actions {
                Menu {
                    #if os(macOS)
                    if job.conversation?.previous != nil {
                        Button("Restore previous draft", systemImage: "arrow.uturn.backward") {
                            DotInbox(connection: connection).restorePrevious(job)
                        }
                        .accessibilityIdentifier("handoff.restoreDraft")
                    }
                    #endif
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
                    guard handoff?.id == job.id, connection.connected, apply(edit, for: job) else {
                        failure = "Couldn’t save this result. Check the task and try again."
                        return
                    }
                    connection.accepted(job, outcome: edit.label)
                    dismiss()
                }
                .disabled(conflict != nil || connection.busy)
                .accessibilityIdentifier("handoff.apply")
            }
        }
    }

    private func apply(_ edit: HandoffEdit, for job: ChatGPTConnection.Handoff) -> Bool {
        let didRestore = connection.reviewRestoration(for: job, outcome: edit.label)
        #if os(macOS)
        let workbench = env.workbench
        workbench.separateUndoStep()
        guard store.applyHandoff(edit, undoManager: workbench.undoManager, didRestore: didRestore) else { return false }
        workbench.snap(edit.label, icon: "checkmark", tone: .accent, ids: [taskID])
        return true
        #else
        return env.actions.perform(edit.label, icon: "checkmark", tone: .accent) { manager in
            store.applyHandoff(edit, undoManager: manager, didRestore: didRestore)
        }
        #endif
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
