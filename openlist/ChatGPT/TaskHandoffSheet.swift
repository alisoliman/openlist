//
//  TaskHandoffSheet.swift
//  openlist
//

import SwiftUI

enum HandoffField: Hashable {
    case instructions, note, item(Int)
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
    @State private var action: TaskHandoff.Action = .checklist
    @State private var instructions = ""
    @State private var shareNote = false
    @State private var revising: UUID?
    @State private var failure: String?
    @State private var modelFailure: ChatGPTError?
    @State private var modelLoad = UUID()
    @State private var confirmingDiscard = false
    @State private var contentHeight: CGFloat = 390
    @FocusState private var field: HandoffField?
    #if os(macOS)
    @State private var agent: TaskHandoff.Agent = CodexTaskAgent.installed ? .codex : .chatGPT
    #else
    @Environment(\.verticalSizeClass) private var vertical
    private let agent: TaskHandoff.Agent = .chatGPT

    // Let the actions scroll with the content when a fixed footer would
    // cover the editor, especially in landscape or with larger type.
    private var inlineActions: Bool {
        field != nil || vertical == .compact || type.isAccessibilitySize
    }
    #endif

    private var connection: ChatGPTConnection { env.chatGPT }
    private var store: Store { env.store }
    private var task: Block? { store.block(id: taskID) }
    private var handoff: ChatGPTConnection.Handoff? { connection.handoffs[taskID] }
    private var shown: ChatGPTConnection.Handoff? { handoff?.id == revising ? nil : handoff }
    private var title: String {
        switch shown?.state {
        case .running: "In progress"
        case .result: "Review · \(shown?.request.agent.rawValue ?? "ChatGPT")"
        case .failed(.limit): "ChatGPT usage limit"
        case .failed: "Handoff stopped"
        case nil: revising == nil ? "Hand off" : "Edit request"
        }
    }

    var body: some View {
        sheet
            .foregroundStyle(HandoffStyle.ink)
            .tint(HandoffStyle.ink)
            .font(HandoffStyle.body)
            .task(id: modelLoad) {
                guard connection.connected, shown == nil else { return }
                failure = nil
                modelFailure = nil
                do { try await connection.loadModels() }
                catch {
                    if !Task.isCancelled { modelFailure = error as? ChatGPTError ?? .unavailable }
                }
            }
            .onChange(of: connection.active?.id) { dismiss() }
            .onChange(of: connection.enabled) { dismiss() }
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
                Image(systemName: shown?.request.action.symbol ?? "paperplane")
                Text(title)
                Spacer()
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
            scroll.frame(height: min(406, contentHeight))
            footer
        }
        .background(HandoffStyle.paper)
        .frame(width: 516)
        #else
        NavigationStack {
            scroll
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !inlineActions { footer }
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
                    }
                }
        }
        .presentationDragIndicator(.visible)
        #endif
    }

    private var scroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let job = shown {
                    taskTitle(job.request.title)
                    switch job.state {
                    case .running:
                        running(job)
                    case .result(let review):
                        HandoffReviewBody(review: review, request: job.request, allowsSteps: allowsSteps,
                                          listTitle: store.list(id: job.request.listID)?.displayTitle ?? "List",
                                          field: $field)
                    case .failed(let reason):
                        Text(reason.localizedDescription).accessibilityIdentifier("handoff.error")
                    }
                } else if let task, store.canHandOff(task), connection.connected {
                    taskTitle(task.text)
                    choices
                    prompt(task)
                    if let handoff, case .result = handoff.state {
                        Text("Sending again replaces this draft and uses your ChatGPT plan.")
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
            #if os(macOS)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
            #endif
            #if os(iOS)
            if inlineActions { footer }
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
    }

    private var choices: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: type >= .xxLarge ? 1 : 2)
        return VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach([TaskHandoff.Action.checklist, .research, .enrich, .code], id: \.self) { choice in
                    let selected = action == choice
                    Button { action = choice } label: {
                        HStack(spacing: 9) {
                            Image(systemName: choice.symbol)
                                .frame(width: 20)
                            Text(choice.name)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            if selected { Image(systemName: "checkmark").font(HandoffStyle.meta.weight(.bold)) }
                        }
                        .font(HandoffStyle.label)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: max(HandoffStyle.hit, 42))
                        .background(HandoffStyle.well, in: .rect(cornerRadius: 12))
                        .overlay {
                            if selected {
                                RoundedRectangle(cornerRadius: 12).strokeBorder(HandoffStyle.ink, lineWidth: 1.5)
                            }
                        }
                        .contentShape(.rect(cornerRadius: 12))
                    }
                    .handoffPress()
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityHint(choice.summary)
                    .accessibilityIdentifier("handoff.\(choice.identifier)")
                }
            }
            Text(action.summary)
                .font(HandoffStyle.meta)
                .foregroundStyle(HandoffStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func prompt(_ task: Block) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Instructions (optional)").font(HandoffStyle.label)
            VStack(alignment: .leading, spacing: 0) {
                TextField(action.example, text: $instructions, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(2...6)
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
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(job.label).font(HandoffStyle.label).accessibilityIdentifier("handoff.working")
                Spacer()
                Text(job.started, style: .timer).monospacedDigit().fixedSize()
            }
            Text("You can keep working in Openlist. Return to this task or Today to review the result before closing the app.")
                .foregroundStyle(HandoffStyle.muted)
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
                        actions {
                            Button { connection.discard(job); dismiss() } label: { Text("Stop").handoffTarget() }
                                .accessibilityIdentifier("handoff.stop")
                        } primary: {
                            Button("Keep working") { dismiss() }
                        }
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
                } else if let modelFailure {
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
        let work = task.listID.map {
            TaskHandoff(taskID: taskID, listID: $0, title: task.text,
                        note: shareNote && !task.note.isEmpty ? task.note : nil,
                        instructions: instructions, action: action, agent: agent, model: connection.selectedModel?.id ?? "")
        }
        return VStack(alignment: .leading, spacing: 8) {
            if work?.canSend == false {
                Text("Shorten the instructions or leave out the note to send this task.")
            } else {
                Text(shareNote && !task.note.isEmpty
                     ? "OpenAI receives the title, instructions and note."
                     : "OpenAI receives only the title and instructions.")
                    .font(HandoffStyle.meta)
                    .foregroundStyle(HandoffStyle.muted)
            }
            #if os(macOS)
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    modelMenu
                    usage
                }
                Spacer(minLength: 0)
                send(work)
            }
            #else
            ViewThatFits(in: .horizontal) {
                HStack { modelMenu.fixedSize(); Spacer(); usage.fixedSize() }
                VStack(alignment: .leading, spacing: 4) { modelMenu; usage }
            }
            send(work)
            #endif
        }
    }

    private var manageUsage: some View {
        Link("Manage usage", destination: ChatGPTAPI.usage)
            .accessibilityIdentifier("handoff.manageUsage")
    }

    private var usage: some View {
        Link(destination: ChatGPTAPI.usage) {
            Text("Using ChatGPT plan · \(Text("Manage usage").underline())")
                .font(HandoffStyle.meta)
                .foregroundStyle(HandoffStyle.muted)
                .handoffTarget()
        }
        .handoffPress()
    }

    @ViewBuilder private var modelMenu: some View {
        if let model = connection.selectedModel {
            Menu {
                if let account = connection.active { Text(connection.accounts.label(account)) }
                #if os(macOS)
                if CodexTaskAgent.installed {
                    Picker("Agent", selection: $agent) {
                        Text("Codex").tag(TaskHandoff.Agent.codex)
                        Text("ChatGPT").tag(TaskHandoff.Agent.chatGPT)
                    }
                    .pickerStyle(.inline)
                }
                #endif
                Picker("Model", selection: Binding(get: { model.id }, set: connection.chooseModel)) {
                    ForEach(connection.models) { Text(verbatim: $0.display_name).tag($0.id) }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 5) {
                    Text(verbatim: "\(agent.rawValue) · \(model.display_name)")
                        .lineLimit(2)
                    Image(systemName: "chevron.down").font(HandoffStyle.meta)
                }
                .font(HandoffStyle.label)
                .handoffTarget()
            }
            #if os(macOS)
            .menuStyle(.button)
            .menuIndicator(.hidden)
            #endif
            .handoffPress()
            .accessibilityIdentifier("handoff.model")
        } else if failure == nil {
            Text("Loading models…").font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
        }
    }

    private func send(_ work: TaskHandoff?) -> some View {
        Button {
            guard let work, connection.send(work, replacing: revising) else {
                failure = "The task or account changed. Check this handoff before trying again."
                return
            }
            dismiss()
        } label: {
            HStack(spacing: 8) {
                Text("Send to \(agent.rawValue)")
                Image(systemName: "arrow.up.right")
            }
        }
        .buttonStyle(HandoffPrimary())
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(work?.canSend != true || connection.selectedModel == nil || connection.busy)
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
            } primary: {
                Button(edit.button) {
                    guard handoff?.id == job.id, connection.connected, apply(edit) else {
                        failure = "Couldn’t save this result. Check the task and try again."
                        return
                    }
                    connection.discard(job)
                    dismiss()
                }
                .disabled(conflict != nil || connection.busy)
                .accessibilityIdentifier("handoff.apply")
            }
        }
    }

    private func apply(_ edit: HandoffEdit) -> Bool {
        #if os(macOS)
        let workbench = env.workbench
        workbench.separateUndoStep()
        guard store.applyHandoff(edit, undoManager: workbench.undoManager) else { return false }
        workbench.snap(edit.label, icon: "checkmark", tone: .accent, ids: [taskID])
        return true
        #else
        return env.actions.perform(edit.label, icon: "checkmark", tone: .accent) { manager in
            store.applyHandoff(edit, undoManager: manager)
        }
        #endif
    }

    private func revise(_ job: ChatGPTConnection.Handoff) {
        action = job.request.action
        shareNote = false
        instructions = job.request.instructions
        #if os(macOS)
        agent = job.request.agent
        #endif
        failure = nil
        revising = job.id
        modelLoad = UUID()
    }
}
