//
//  HandoffControls.swift
//  openlist
//

import SwiftUI

/// The same task and review, with the type, wells and controls of its host.
enum HandoffStyle {
    #if os(macOS)
    static let ink = NX.ink, muted = NX.textSecondary, paper = NX.surface
    static let well = NX.well, edge = NX.border, inverse = NX.onPrimary
    static let title = Font.system(size: NXType.largeTitle, weight: .bold)
    static let body = Font.system(size: NXType.subhead)
    static let label = Font.system(size: NXType.body, weight: .semibold)
    static let meta = Font.system(size: NXType.callout)
    static let hit: CGFloat = 32
    #else
    static let ink = OL.ink, muted = OL.muted, paper = OL.card
    static let well = OL.sunken, edge = OL.line, inverse = OL.onAccent
    static let title = Font.title2.bold()
    static let body = Font.body, label = OLFont.button, meta = OLFont.meta
    static let hit: CGFloat = 44
    #endif
}

extension View {
    /// Keep the touch area inside the button's label, including text-only actions.
    func handoffTarget() -> some View {
        #if os(iOS)
        frame(minWidth: HandoffStyle.hit, minHeight: HandoffStyle.hit).contentShape(.rect)
        #else
        self
        #endif
    }

    func handoffPress() -> some View {
        #if os(macOS)
        buttonStyle(NXPressable(.dim))
        #else
        buttonStyle(OLPressStyle())
        #endif
    }
}

struct HandoffPlanUsage: View {
    var body: some View {
        Link("Using ChatGPT plan", destination: ChatGPTAPI.usage)
            .handoffPress()
            .underline()
            .help("Manage usage in ChatGPT")
            .accessibilityHint("Manage usage in ChatGPT")
            .accessibilityIdentifier("handoff.planUsage")
    }
}

/// Preview exactly the fields in this request. Opening it is local.
struct HandoffSharingPreview: View {
    let work: TaskHandoff
    let summary: String
    let offline: Bool
    @State private var showing = false

    private var title: String { offline ? "Offline preview · Sample data only" : summary }

    var body: some View {
        #if os(macOS)
        Button { showing = true } label: {
            Image(systemName: "info.circle")
                .font(HandoffStyle.body)
                .foregroundStyle(HandoffStyle.muted)
                .frame(minWidth: 26, minHeight: 28)
                .contentShape(.rect)
        }
        .handoffPress()
        .accessibilityLabel("What will be shared?")
        .help(title)
        .accessibilityIdentifier("handoff.payload")
        .popover(isPresented: $showing) {
            preview
                .frame(width: 335)
                .frame(maxHeight: 340)
                .background(HandoffStyle.paper)
        }
        #else
        Button { showing = true } label: {
            Label(work.note == nil ? "What’s shared?" : "Includes note", systemImage: "info.circle")
                .frame(minHeight: HandoffStyle.hit)
                .contentShape(.rect)
        }
        .handoffPress()
        .accessibilityIdentifier("handoff.payload")
        .sheet(isPresented: $showing) {
            NavigationStack {
                preview
                    .navigationTitle("What’s shared")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showing = false }
                                .accessibilityIdentifier("handoff.payloadDone")
                        }
                    }
            }
            .presentationDetents([.medium, .large])
            .olSheet()
        }
        #endif
    }

    private var preview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(HandoffStyle.label)
                Divider()
                Text(verbatim: work.title)
                    .font(HandoffStyle.label)
                    .accessibilityIdentifier("handoff.payloadTitle")
                if !work.instructions.isEmpty {
                    Text(verbatim: work.instructions)
                        .accessibilityIdentifier("handoff.payloadInstructions")
                }
                if let note = work.note {
                    Divider()
                    Text("Task note").font(HandoffStyle.label)
                    Text(verbatim: note).accessibilityIdentifier("handoff.payloadNote")
                }
                if work.agent != .dot && !offline {
                    Divider()
                    HandoffPlanUsage().handoffTarget()
                }
            }
            .font(HandoffStyle.body)
            .foregroundStyle(HandoffStyle.ink)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

struct HandoffPrimary: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(HandoffStyle.label)
            .foregroundStyle(HandoffStyle.inverse)
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            #if os(iOS)
            .frame(maxWidth: .infinity, minHeight: 50)
            #else
            .frame(minHeight: 38)
            #endif
            .background(HandoffStyle.ink, in: .capsule)
            .contentShape(.capsule)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

/// A first-class action beside the other controls on an open task.
struct HandoffButton: View {
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: "text.bubble")
                if !type.isAccessibilitySize { Text("Ask…") }
            }
            .font(HandoffStyle.label)
            .foregroundStyle(HandoffStyle.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(minHeight: HandoffStyle.hit)
            .background(HandoffStyle.well, in: .capsule)
            .contentShape(.capsule)
        }
        .handoffPress()
        .fixedSize(horizontal: true, vertical: false)
        .help("Ask for help on this task")
        .accessibilityLabel("Ask for help")
        .accessibilityIdentifier("detail.handoff")
    }
}

extension TaskHandoff.Action {
    var symbol: String {
        switch self {
        case .checklist: "checklist"
        case .research: "globe"
        case .enrich: "square.and.pencil"
        case .code: "chevron.left.forwardslash.chevron.right"
        }
    }

    var name: String {
        switch self {
        case .checklist: "Make a list"
        case .research: "Research"
        case .enrich: "Write a note"
        case .code: "Draft code"
        }
    }

    var startLabel: String {
        switch self {
        case .checklist: "Make checklist"
        case .research: "Search the web"
        case .enrich: "Draft note"
        case .code: "Draft code"
        }
    }

    var summary: String {
        switch self {
        case .checklist: "Choose steps or separate tasks."
        case .research: "Findings with source links."
        case .enrich: "A draft, calculation or summary."
        case .code: "Code to copy. No project access."
        }
    }

    var example: String {
        switch self {
        case .checklist: "e.g. Five steps"
        case .research: "e.g. Show prices"
        case .enrich: "e.g. A short email"
        case .code: "e.g. Use Swift"
        }
    }

    var identifier: String {
        switch self {
        case .checklist: "checklist"
        case .research: "research"
        case .enrich: "enrich"
        case .code: "code"
        }
    }
}

/// Keep the count between two full-size targets. VoiceOver can adjust it
/// as one control, and holding a button repeats for longer stays.
struct HandoffCounter: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var display: String?

    var body: some View {
        HStack(spacing: 0) {
            step(-1)
            if let display {
                Text(verbatim: display)
                    .font(HandoffStyle.label)
                    .monospacedDigit()
                    .frame(minWidth: 17)
            } else {
                Divider().frame(height: 16)
            }
            step(1)
        }
        .foregroundStyle(HandoffStyle.ink)
        .background(HandoffStyle.well, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(String(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: adjust(1)
            case .decrement: adjust(-1)
            @unknown default: break
            }
        }
    }

    private func step(_ amount: Int) -> some View {
        let enabled = range.contains(value + amount)
        return Button { adjust(amount) } label: {
            Image(systemName: amount > 0 ? "plus" : "minus")
                .font(HandoffStyle.meta.weight(.semibold))
                .frame(width: HandoffStyle.hit, height: HandoffStyle.hit)
                .contentShape(.rect)
        }
        .handoffPress()
        .buttonRepeatBehavior(.enabled)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.32)
        .accessibilityLabel(amount > 0 ? "Increase \(label)" : "Decrease \(label)")
    }

    private func adjust(_ amount: Int) {
        let next = value + amount
        if range.contains(next) { value = next }
    }
}
