//
//  HandoffReviewBody.swift
//  openlist
//

import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct HandoffReviewBody: View {
    @Bindable var review: HandoffReview
    let request: TaskHandoff
    let allowsSteps: Bool
    let listTitle: String
    @FocusState.Binding var field: HandoffField?
    @Environment(\.dynamicTypeSize) private var type
    @State private var editing = false
    @State private var copied = false

    var body: some View {
        Group {
            if review.result.tasks.isEmpty { note } else { checklist }
        }
        .onChange(of: review.result) { copied = false }
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 10) {
            if allowsSteps {
                HStack(spacing: 4) {
                    destination("Steps", asTasks: false)
                    destination("Tasks", asTasks: true)
                }
                .padding(4)
                .background(HandoffStyle.well, in: .capsule)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Add as")
            }
            HStack(spacing: 12) {
                Text(verbatim: review.asTasks || !allowsSteps ? "Add to “\(listTitle)” as separate tasks." : "Add as steps under this task.")
                    .font(HandoffStyle.meta)
                    .foregroundStyle(HandoffStyle.muted)
                Spacer(minLength: 0)
                Button { editing.toggle() } label: {
                    Text(editing ? "Done" : "Edit")
                        .font(HandoffStyle.label)
                        .frame(minWidth: HandoffStyle.hit, minHeight: HandoffStyle.hit)
                        .contentShape(.rect)
                }
                .handoffPress()
                .accessibilityIdentifier("handoff.editItems")
            }
            HandoffChecklistRows(review: review, field: $field, editing: editing)
        }
    }

    private func destination(_ label: String, asTasks: Bool) -> some View {
        let selected = review.asTasks == asTasks
        return Button { review.asTasks = asTasks } label: {
            Text(label)
                .font(HandoffStyle.label)
                .foregroundStyle(selected ? HandoffStyle.ink : HandoffStyle.muted)
                .frame(maxWidth: .infinity, minHeight: HandoffStyle.hit)
                .background(selected ? HandoffStyle.paper : Color.clear, in: .capsule)
                .contentShape(.capsule)
        }
        .handoffPress()
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(asTasks ? "handoff.asTasks" : "handoff.asSteps")
    }

    private var note: some View {
        let findings = editing ? nil : review.result.findings
        let sources = review.result.sources
        let remaining = findings?.sourcesOutsideOptions(count: sources.count) ?? Array(sources.indices)
        let heading = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 14))
        return VStack(alignment: .leading, spacing: 12) {
            heading {
                if findings != nil {
                    if review.result.selection.isEmpty {
                        Label("Shortlist options", systemImage: "bookmark")
                            .foregroundStyle(HandoffStyle.muted)
                    } else {
                        Button { review.result.selection = [] } label: {
                            Text("\(review.result.selection.count) selected · Clear").handoffTarget()
                        }
                        .accessibilityIdentifier("handoff.clearSelection")
                    }
                } else {
                    Text(request.action == .research ? "Findings" : request.action == .code ? "Code" : "Note")
                        .foregroundStyle(HandoffStyle.muted)
                }
                if !type.isAccessibilitySize { Spacer(minLength: 0) }
                HStack(spacing: 14) {
                    Button {
                        let output = review.result.noteToAppend
                        #if os(macOS)
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(output, forType: .string)
                        #else
                        UIPasteboard.general.string = output
                        copied = true
                        #endif
                    } label: {
                        Text(copied ? "Copied" : "Copy").handoffTarget()
                    }
                    .accessibilityIdentifier("handoff.copy")
                    if review.result.selection.isEmpty {
                        Button {
                            editing.toggle()
                            field = editing ? .note : nil
                        } label: {
                            Text(editing ? "Done" : "Edit").handoffTarget()
                        }
                        .accessibilityIdentifier("handoff.edit")
                    }
                }
            }
            .font(HandoffStyle.label)
            .handoffPress()
            .frame(minHeight: HandoffStyle.hit)
            .onChange(of: review.result) { copied = false }
            if let findings {
                HandoffComparison(findings: findings, sources: sources, selection: $review.result.selection)
            } else {
                noteBody
            }
            if !remaining.isEmpty {
                Text(remaining.count == sources.count ? "Sources" : "Other sources")
                    .font(HandoffStyle.label)
                    .foregroundStyle(HandoffStyle.muted)
                    .padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)
                ForEach(remaining, id: \.self) { index in
                    let source = sources[index]
                    Link(destination: source.url) {
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(HandoffStyle.meta.weight(.semibold))
                                .frame(width: 26, height: 26)
                                .background(HandoffStyle.well, in: .circle)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: source.title).font(HandoffStyle.label)
                                if let host = source.url.host(), host != source.title {
                                    Text(verbatim: host)
                                        .font(HandoffStyle.meta)
                                        .foregroundStyle(HandoffStyle.muted)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right").font(HandoffStyle.meta)
                        }
                        .frame(minHeight: HandoffStyle.hit)
                        .contentShape(.rect)
                    }
                    .handoffPress()
                    .accessibilityIdentifier("handoff.source.\(index)")
                }
            }
        }
    }

    private var noteBody: some View {
        Group {
            if editing {
                TextField("Note", text: $review.result.editableNote, axis: .vertical)
                    .textFieldStyle(.plain)
                    .focused($field, equals: .note)
                    .accessibilityIdentifier("handoff.editNote")
            } else if review.result.sources.isEmpty {
                Text(verbatim: review.result.note).textSelection(.enabled)
                    .accessibilityIdentifier("handoff.result")
            } else {
                HandoffCitedText(text: review.result.note, sources: review.result.sources)
                    .accessibilityIdentifier("handoff.result")
            }
        }
        .font(request.action == .code ? HandoffStyle.body.monospaced() : HandoffStyle.body)
        .lineSpacing(4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(15)
        .background(HandoffStyle.well, in: .rect(cornerRadius: 14))
    }
}

/// Use the same choices in the inspector and full review. Squares mean
/// inclusion in a draft. Openlist's circles still mean task completion.
private struct HandoffChecklistRows: View {
    @Bindable var review: HandoffReview
    @FocusState.Binding var field: HandoffField?
    var editing = false
    var inTask = false

    var body: some View {
        VStack(spacing: 0) {
            ForEach(review.result.tasks.indices, id: \.self) { index in
                if index != 0 { Divider().padding(.leading, 32) }
                item(index)
            }
        }
    }

    private func item(_ index: Int) -> some View {
        let selected = !review.excluded.contains(index)
        return HStack(alignment: .center, spacing: 6) {
            Button {
                if selected { review.excluded.insert(index) } else { review.excluded.remove(index) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: selected ? "checkmark.square.fill" : "square")
                        .font(.title3)
                        .foregroundStyle(selected ? HandoffStyle.ink : HandoffStyle.muted)
                        .frame(width: editing ? HandoffStyle.hit : 24)
                    if !editing {
                        Text(verbatim: review.result.tasks[index])
                            .foregroundStyle(selected ? HandoffStyle.ink : HandoffStyle.muted)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(minHeight: HandoffStyle.hit)
                .contentShape(.rect)
            }
            .handoffPress()
            .accessibilityLabel(review.result.tasks[index])
            .accessibilityValue(selected ? "Included" : "Excluded")
            .accessibilityHint(selected ? "Exclude from this list" : "Include in this list")
            .accessibilityIdentifier(inTask ? "detail.include.\(index)" : "handoff.include.\(index)")
            if editing {
                TextField("Title", text: $review.result.tasks[index], axis: .vertical)
                    .textFieldStyle(.plain)
                    .focused($field, equals: .item(index))
                    .foregroundStyle(selected ? HandoffStyle.ink : HandoffStyle.muted)
                    .labelsHidden()
                    .accessibilityLabel("Item \(index + 1)")
                    .accessibilityIdentifier("handoff.item.\(index)")
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(minHeight: HandoffStyle.hit)
                    .background(HandoffStyle.well, in: .rect(cornerRadius: 9))
            }
        }
        .padding(.vertical, inTask ? 1 : 4)
    }
}

#if os(macOS)
typealias HandoffEnvironment = AppEnvironment
#else
typealias HandoffEnvironment = PhoneEnvironment
#endif

extension HandoffEdit {
    /// The inspector and full review can be open at the same time. Commit
    /// exactly the visible selection, or leave the result open for review.
    @MainActor
    func save(for job: ChatGPTConnection.Handoff, in env: HandoffEnvironment) -> Bool {
        let chat = env.chatGPT, store = env.store
        guard chat.draftAccount != nil, !chat.busy, let current = chat.handoffs[request.taskID],
              current.id == job.id, current.request == request, case .result(let review) = current.state,
              review.result == result, review.excluded == excluded,
              let task = store.block(id: request.taskID),
              placement == (review.asTasks || !store.canAddHandoffSteps(task) ? .list : .steps) else { return false }
        let restore = chat.reviewRestoration(for: current, outcome: label)
        #if os(macOS)
        let workbench = env.workbench
        workbench.separateUndoStep()
        guard store.applyHandoff(self, undoManager: workbench.undoManager, didRestore: restore) else { return false }
        workbench.snap(label, icon: "checkmark", tone: .accent, ids: [request.taskID])
        #else
        let saved = env.actions.perform(label, icon: "checkmark", tone: .accent) { manager in
            store.applyHandoff(self, undoManager: manager, didRestore: restore)
        }
        guard saved else { return false }
        #endif
        chat.accepted(current, outcome: label)
        return true
    }
}

extension ChatGPTConnection.Handoff {
    /// Only offer one-step acceptance if we can show every item and the
    /// destination is the task itself. Longer lists keep the full editor.
    @MainActor
    func stepsInTask(_ store: Store) -> HandoffReview? {
        guard request.action == .checklist, case .result(let review) = state, !review.asTasks,
              (1...4).contains(review.result.tasks.count),
              review.result.tasks.allSatisfy({ !$0.isEmpty && $0.count <= 72 && !$0.contains(where: \.isNewline) }),
              let task = store.block(id: request.taskID), store.canHandOff(task), store.canAddHandoffSteps(task)
        else { return nil }
        return review
    }
}

struct HandoffTaskChecklist: View {
    let job: ChatGPTConnection.Handoff
    @Bindable var review: HandoffReview
    let commit: () -> Void
    let open: () -> Void
    @Environment(HandoffEnvironment.self) private var env
    @FocusState private var field: HandoffField?
    @State private var failed = false

    var body: some View {
        let edit = HandoffEdit(request: job.request, result: review.result, placement: .steps, excluded: review.excluded)
        let conflict = env.store.handoffConflict(edit)
        VStack(alignment: .leading, spacing: 8) {
            Button(action: open) {
                HStack(spacing: 6) {
                    Label(job.request.agent.rawValue, systemImage: "checklist").foregroundStyle(HandoffStyle.muted)
                    Spacer(minLength: 4)
                    Text("Review")
                    Image(systemName: "chevron.forward").font(HandoffStyle.meta)
                }
                .font(HandoffStyle.label)
                .frame(minHeight: HandoffStyle.hit)
                .contentShape(.rect)
            }
            .handoffPress()
            .accessibilityHint("Edit the draft or add separate tasks")
            .accessibilityIdentifier("detail.handoffStatus")
            HandoffChecklistRows(review: review, field: $field, inTask: true)
            if let conflict {
                Text(conflict).font(HandoffStyle.meta)
            } else if failed {
                Text("Couldn’t add these steps. Open Review to check the draft.").font(HandoffStyle.meta)
            }
            Button(edit.button) {
                commit()
                failed = !edit.save(for: job, in: env)
            }
            .buttonStyle(HandoffPrimary())
            .disabled(conflict != nil || env.chatGPT.busy || env.chatGPT.draftAccount == nil)
            .accessibilityIdentifier("detail.addSteps")
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(HandoffStyle.body)
        .foregroundStyle(HandoffStyle.ink)
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Divider() }
        .onChange(of: review.excluded) { failed = false }
    }
}

/// Ask for a change in the same review. Only an explicit submission makes
/// a request. Local edits are part of the visible draft, never a task save.
struct HandoffRefinement: View {
    let connection: ChatGPTConnection
    let job: ChatGPTConnection.Handoff
    @Bindable var review: HandoffReview
    @FocusState.Binding var field: HandoffField?
    @State private var failed = false

    private var words: String { review.pendingChange.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var offline: Bool {
        #if DEBUG
        connection.storage is HandoffSample
        #else
        false
        #endif
    }

    private var changeNotice: String {
        if offline {
            return review.result.findings == nil ? "Offline preview · Sample replies" : "Offline sample. Try “Free cancellation” or “Cheapest”."
        }
        let prompt = "ChatGPT receives the title, request, selected draft and changes."
        return job.request.action == .research ? prompt + " Search terms may reach other providers." : prompt
    }

    private var fits: Bool {
        guard !words.isEmpty else { return false }
        let turn = TaskHandoff.Revision(draft: review.revisionText, requests: job.changes + [words])
        return turn.fits(job.request)
    }

    var body: some View {
        let ready = fits
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Ask for a change…", text: $review.pendingChange)
                    .font(HandoffStyle.body)
                    .textFieldStyle(.plain)
                    .focused($field, equals: .feedback)
                    .onSubmit(send)
                    .onChange(of: review.pendingChange) { failed = false }
                    .accessibilityLabel("Ask ChatGPT for a change")
                    .accessibilityIdentifier("handoff.refinement")
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title)
                        .frame(width: HandoffStyle.hit, height: HandoffStyle.hit)
                        .contentShape(.circle)
                }
                .handoffPress()
                .disabled(!ready || connection.busy)
                .opacity(ready ? 1 : 0.35)
                .accessibilityLabel("Send change to ChatGPT")
                .accessibilityIdentifier("handoff.refine")
            }
            .padding(.leading, 14)
            .padding(.trailing, 5)
            .padding(.vertical, 4)
            .background(HandoffStyle.well, in: .rect(cornerRadius: 15))
            if failed {
                Text("Couldn’t revise this draft. Check the task or account.").font(HandoffStyle.meta)
            } else if !words.isEmpty && !ready {
                Text("Use a shorter request and select what to keep.").font(HandoffStyle.meta)
            } else if field == .feedback || !words.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(changeNotice).fixedSize(horizontal: false, vertical: true)
                    if !offline { HandoffPlanUsage() }
                }
                .font(HandoffStyle.meta)
                .foregroundStyle(HandoffStyle.muted)
            }
        }
    }

    private func send() {
        guard fits, !connection.busy else { return }
        failed = !connection.refine(job, change: words)
        if !failed { field = nil }
    }
}
