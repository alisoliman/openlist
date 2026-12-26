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
        if review.result.tasks.isEmpty { note } else { checklist }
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
            VStack(spacing: 0) {
                ForEach(review.result.tasks.indices, id: \.self) { index in
                    if index != 0 { Divider().padding(.leading, 32) }
                    item(index)
                }
            }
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

    private func item(_ index: Int) -> some View {
        let selected = !review.excluded.contains(index)
        return HStack(alignment: .center, spacing: 6) {
            Button {
                if selected { review.excluded.insert(index) } else { review.excluded.remove(index) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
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
            .accessibilityIdentifier("handoff.include.\(index)")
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
        .padding(.vertical, 4)
    }

    private var note: some View {
        let heading = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 14))
        return VStack(alignment: .leading, spacing: 12) {
            heading {
                Text(request.action == .research ? "Findings" : request.action == .code ? "Code" : "Note")
                    .foregroundStyle(HandoffStyle.muted)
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
                    Button {
                        editing.toggle()
                        field = editing ? .note : nil
                    } label: {
                        Text(editing ? "Done" : "Edit").handoffTarget()
                    }
                    .accessibilityIdentifier("handoff.edit")
                }
            }
            .font(HandoffStyle.label)
            .handoffPress()
            .frame(minHeight: HandoffStyle.hit)
            .onChange(of: review.result.note) { copied = false }
            Group {
                if editing {
                    TextField("Note", text: $review.result.note, axis: .vertical)
                        .textFieldStyle(.plain)
                        .focused($field, equals: .note)
                        .accessibilityIdentifier("handoff.editNote")
                } else if review.result.sources.isEmpty {
                    Text(verbatim: review.result.note).textSelection(.enabled)
                        .accessibilityIdentifier("handoff.result")
                } else {
                    Text(citedText)
                        .accessibilityIdentifier("handoff.result")
                }
            }
            .font(request.action == .code ? HandoffStyle.body.monospaced() : HandoffStyle.body)
            .lineSpacing(4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(15)
            .background(HandoffStyle.well, in: .rect(cornerRadius: 14))
            if !review.result.sources.isEmpty {
                Text("Sources")
                    .font(HandoffStyle.label)
                    .foregroundStyle(HandoffStyle.muted)
                    .padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(review.result.sources.enumerated()), id: \.offset) { index, source in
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

    /// Keep model output literal. Never activate arbitrary Markdown, app
    /// schemes, HTML or image loads when the user opens a proposal.
    private var citedText: AttributedString {
        let text = review.result.note
        var output = AttributedString()
        var start = text.startIndex
        for match in text.matches(of: /\[(\d{1,3})\]/) {
            guard let number = Int(match.1), number > 0, number <= review.result.sources.count else { continue }
            output += AttributedString(text[start..<match.range.lowerBound])
            var marker = AttributedString(match.0)
            marker.link = review.result.sources[number - 1].url
            marker.underlineStyle = .single
            output += marker
            start = match.range.upperBound
        }
        output += AttributedString(text[start...])
        return output
    }
}
