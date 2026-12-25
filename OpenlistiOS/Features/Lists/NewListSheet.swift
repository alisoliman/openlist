//
//  NewListSheet.swift
//  OpenlistiOS
//

import SwiftUI

/// New list (`PhoneNewList`): a sheet over the keyboard, the page behind it
/// dimmed. The list's ring in the colour picked beside its name, typed in
/// 26 pt bold, and the ink ✓, which fills once there's a name; under them
/// eight colour rings, the picked one ringed in ink, and the line saying
/// where the rest is ("Sections, icon and sharing live in list options
/// later."). ✓ or Return makes the list and opens it. Lists' + opens it, and
/// a list's "New list inside", on iPhone and iPad alike.
struct NewListSheet: View {
    /// The list to make it inside, for "New list inside".
    var parent: TaskList?
    /// The list made, which its opener goes to.
    let created: (TaskList) -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var name = ""
    @State private var accent: ListAccent
    @State private var height: CGFloat = 170
    @FocusState private var focused: Bool
    /// The name's 26 pt, growing with the text size.
    @ScaledMetric(relativeTo: .title) private var nameSize: CGFloat = 26

    /// The eight colours the sheet offers, in the artboard's order; the
    /// other three are List appearance's. The artboard's last two rings
    /// (a light grey and the ink) aren't list colours: graphite is the grey,
    /// and the ink is the Inbox's, so violet takes its place.
    static let colours: [ListAccent] = [.indigo, .orange, .green, .pink, .brown, .blue, .graphite, .violet]

    /// The rings on offer: the eight, and first among them a list inside
    /// another's own colour when it's none of them (red, amber or teal), so
    /// it starts picked as it is.
    private let offered: [ListAccent]

    init(parent: TaskList? = nil, lists: [TaskList], created: @escaping (TaskList) -> Void) {
        self.parent = parent
        self.created = created
        let accent = parent?.accent ?? Self.suggestedColour(besides: lists)
        _accent = State(initialValue: accent)
        offered = Self.offeredColours(starting: accent)
    }

    /// The eight, after `accent` when it isn't one of them.
    static func offeredColours(starting accent: ListAccent) -> [ListAccent] {
        colours.contains(accent) ? colours : [accent] + colours
    }

    /// The first of the sheet's colours no list wears yet, in the order a
    /// new library meets them (green first, as the artboard's "Garden"),
    /// else the one fewest lists wear.
    static func suggestedColour(besides lists: [TaskList]) -> ListAccent {
        let order: [ListAccent] = [.green, .indigo, .orange, .blue, .pink, .violet, .brown, .graphite]
        let worn = lists.filter { !$0.isSystemInbox }.map(\.accent)
        return order.min { lhs, rhs in
            let left = worn.count { $0 == lhs }, right = worn.count { $0 == rhs }
            return left != right ? left < right : order.firstIndex(of: lhs)! < order.firstIndex(of: rhs)!
        } ?? .green
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let scrolls = dynamicTypeSize.isAccessibilitySize
        Group {
            if scrolls {
                // At the largest sizes the name and rings can be taller than
                // the room over the keyboard: the sheet scrolls.
                ScrollView {
                    content.onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
                }
                .frame(idealHeight: height)
                .scrollBounceBehavior(.basedOnSize)
            } else {
                content
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { if !scrolls { height = $0 } }
        .presentationDetents([.height(height)])
        .olSheet(grabber: false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(parent == nil ? "New list" : "New list inside \(parent?.displayTitle ?? "")")
        .accessibilityIdentifier("sheet.newList")
        .onAppear { focused = true }
        // Somewhere else taking the screen takes the sheet with it.
        .onChange(of: env.navigator.arrivals) { dismiss() }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                OLListRing(hex: accent.hex, progress: 0, size: 30)
                    .animation(style.fading(OLStyle.snappy), value: accent)
                TextField("List name", text: $name, prompt: Text("List name").foregroundStyle(OL.muted))
                    .font(.system(size: nameSize, weight: .bold))
                    .tracking(-0.02 * nameSize)
                    .foregroundStyle(OL.ink)
                    .tint(OL.ink)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(create)
                    .accessibilityIdentifier("newList.name")
                create(enabled: !trimmed.isEmpty)
            }
            colours
                .padding(.top, 18)
            Text("Sections, icon and sharing live in list options later.")
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // Esc puts it away, as Capture's does.
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
        }
    }

    /// The ink ✓: a grey well until there's a name, then ink.
    private func create(enabled: Bool) -> some View {
        Button(action: create) {
            Image(systemName: "checkmark")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(enabled ? OL.onAccent : OL.lineStrong)
                .frame(width: 40, height: 40)
                .background(enabled ? OL.accent : OL.sunken, in: .circle)
                .contentShape(.hoverEffect, .circle)
                .padding(2)
                .contentShape(.circle)
        }
        .buttonStyle(OLPressStyle())
        .disabled(!enabled)
        .keyboardShortcut(.return, modifiers: .command)
        .animation(style.fading(OLStyle.snappy), value: enabled)
        .accessibilityLabel("Create list")
        .accessibilityIdentifier("newList.create")
    }

    /// The eight rings, half full, in their colours, across the sheet; the
    /// picked one ringed in ink, the ring sliding to a new pick.
    private var colours: some View {
        HStack(spacing: 0) {
            ForEach(offered) { colour in
                let isOn = colour == accent
                Button {
                    withAnimation(style.fading(OLStyle.snappy)) { accent = colour }
                } label: {
                    OLListRing(hex: colour.hex, progress: 0.5, size: 26)
                        .frame(width: 36, height: 36)
                        .overlay {
                            if isOn {
                                Circle().strokeBorder(OL.ink, lineWidth: 2)
                                    .matchedGeometryEffect(id: "picked", in: picks)
                            }
                        }
                        .contentShape(.hoverEffect, .circle)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel(colour.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("newList.colour.\(colour.rawValue)")
            }
        }
        .padding(.horizontal, -4)
        .olHaptic(.selection, trigger: accent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Colour")
    }

    @Namespace private var picks

    /// Makes the list and opens it. One that can't be made puts the sheet
    /// away too, so the tray or notice saying why isn't hidden behind it.
    private func create() {
        guard !trimmed.isEmpty else { return }
        let list = env.actions.createList(named: trimmed, under: parent, accent: accent)
        dismiss()
        if let list { created(list) }
    }
}
