import SwiftUI

/// A section footer that stays in the document while the next task is typed.
struct ListSectionTaskEntry: View {
    let headingID: UUID
    let headingTitle: String
    let usesHeadingActions: Bool
    @Binding var activeSection: UUID?
    @Binding var draft: String
    let addTask: (String) -> Bool
    @FocusState private var isFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var title: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isActive: Bool { activeSection == headingID }

    var body: some View {
        if usesHeadingActions {
            // The one open editor sits on the same baseline as the task it will become.
            editor
                .background {
                    OLTaskRowMetrics.highlightShape.fill(OL.sunken)
                        .padding(.horizontal, -OLTaskRowMetrics.highlightOutset)
                }
                .padding(.vertical, 5)
        } else {
            phoneFooter
        }
    }

    private var phoneFooter: some View {
        Group {
            if isActive {
                editor
            } else {
                Button { activeSection = headingID } label: {
                    Label(title.isEmpty ? "Add task" : "Continue task", systemImage: "plus")
                        .font(OLFont.note)
                        .foregroundStyle(OL.muted)
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel(title.isEmpty ? "Add task under \(headingTitle)" : "Continue task under \(headingTitle)")
                .accessibilityIdentifier("list.inlineAdd.\(headingID)")
            }
        }
        .background(OL.surface, in: .rect(cornerRadius: 6))
        .olFieldBorder(focused: isFocused)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
    }

    private var editor: some View {
        HStack(spacing: usesHeadingActions ? OLRowDensity.list.gap : 6) {
            if usesHeadingActions {
                let ring = OLRowDensity.list.ring(at: typeSize)
                Circle()
                    .strokeBorder(OL.lineStrong, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .frame(width: ring, height: ring)
                    .accessibilityHidden(true)
            }
            TextField("Task name", text: $draft, prompt: Text("Task name").foregroundStyle(OL.muted))
                .font(OLFont.rowTitle)
                .padding(.leading, usesHeadingActions ? 0 : 14)
                .frame(minHeight: 44)
                .focused($isFocused)
                .submitLabel(.next)
                .onSubmit(submit)
                .task { isFocused = true }
                .onKeyPress(.escape) {
                    guard usesHeadingActions else { return .ignored }
                    close()
                    return .handled
                }
                .accessibilityLabel("Task name under \(headingTitle)")
                .accessibilityIdentifier("list.inlineTaskField")
            HStack(spacing: 0) {
                if usesHeadingActions || title.isEmpty {
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(OL.muted)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .olShapeButton(.circle, inset: 4)
                    .accessibilityLabel("Close task entry")
                }
                if !title.isEmpty {
                    Button(action: submit) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 25, weight: .semibold))
                            .foregroundStyle(OL.accentText)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .olShapeButton(.circle, inset: 4)
                    .accessibilityLabel("Add task")
                }
            }
        }
        .accessibilityAction(.escape, close)
    }

    private func close() {
        if title.isEmpty { draft = "" }
        isFocused = false
        activeSection = nil
    }

    private func submit() {
        if title.isEmpty {
            close()
        } else if addTask(title) {
            draft = ""
            isFocused = true
        }
    }
}
