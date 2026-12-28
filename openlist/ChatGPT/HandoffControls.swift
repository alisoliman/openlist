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
                Image(systemName: "paperplane")
                if !type.isAccessibilitySize { Text("Hand off") }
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
        .help("Choose what to hand off and who can help")
        .accessibilityLabel("Hand off")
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

    var outcome: String {
        switch self {
        case .research: "Findings with sources"
        case .checklist: "Steps or new tasks"
        case .enrich: "A draft or summary"
        case .code: "A snippet to review"
        }
    }

    var summary: String {
        switch self {
        case .checklist: "Get steps for this task or new to-dos for its list."
        case .research: "Get an answer with sources. Search providers may receive queries about this task."
        case .enrich: "Get a draft, calculation or summary from the details you share."
        case .code: "Get code to review and copy. The agent can’t access your project or run changes."
        }
    }

    var example: String {
        switch self {
        case .checklist: "e.g. Keep it to five steps I can do this week"
        case .research: "e.g. Compare three options and include prices"
        case .enrich: "e.g. Draft a short email asking about availability"
        case .code: "e.g. Use Swift and include a test"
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
