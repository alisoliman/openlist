//
//  NextListAppearance.swift
//  openlist
//

import SwiftUI

/// Icon & Colour, from the list's tile or its options' Icon & Colour…: as
/// the iPhone's PhoneListStyle, the list's ring (the default) or one of ten
/// symbols, drawn in its colour, and the eleven colours. Each pick is one
/// change the tray can undo.
struct ListAppearancePicker: View {
    let list: TaskList

    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library

    var body: some View {
        let style = env.workbench.style
        let glyph = list.glyph
        // A symbol from elsewhere draws as itself, so the ring isn't marked.
        let ringed = !ListIcon.isSymbolName(glyph)
        VStack(alignment: .leading, spacing: 10) {
            NXCapsTitle(text: "Icon")
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 4), count: 11), spacing: 4) {
                // The ring, which every list wears until a symbol is picked.
                cell(isOn: ringed, label: ListIcon.title(for: ListIcon.ring)) {
                    NXProgressRing(progress: library.progress(of: list.id), color: list.nxColor, size: 16)
                } pick: { env.workbench.setAppearance(icon: ListIcon.ring, for: list) }
                ForEach(ListIcon.symbols, id: \.self) { name in
                    cell(isOn: glyph == name, label: ListIcon.title(for: name)) {
                        Image(systemName: name).font(.system(size: NXGlyph.row, weight: .medium)).foregroundStyle(list.nxColor)
                    } pick: { env.workbench.setAppearance(icon: name, for: list) }
                }
            }
            NXHairline(NX.border)
                .padding(.vertical, 2)
            NXCapsTitle(text: "Colour")
            HStack(spacing: 2) {
                ForEach(ListAccent.allCases) { accent in
                    let isOn = list.accent == accent
                    Button { env.workbench.setAppearance(accent: accent, for: list) } label: {
                        Circle()
                            .fill(accent.color)
                            .frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(NX.ink(isOn ? 0.62 : 0), lineWidth: 2).padding(-3))
                            .padding(5)
                    }
                    .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.06), radius: 8, padding: EdgeInsets()))
                    .accessibilityLabel("\(accent.title) list colour")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, -5)
        }
        .padding(14)
        // The eleven icons' width (11 × 30 + 10 × 4) inside the padding,
        // which the colours share.
        .frame(width: 398)
        .presentationBackground(NX.card)
        .tint(style.controlTint)
        // Presented from the list's header, outside the Next shell's style.
        .environment(\.nextStyle, style)
    }

    /// One icon's cell: the chosen one on a darker grey ringed in the ink,
    /// as the phone's grid marks it.
    private func cell<Content: View>(isOn: Bool, label: String, @ViewBuilder content: () -> Content,
                                     pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            content()
                .frame(width: 30, height: 30)
                .overlay {
                    if isOn { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NX.ink, lineWidth: 1.5) }
                }
        }
        .buttonStyle(NXHoverButtonStyle(hover: isOn ? NX.ink(0.16) : NX.hoverFill,
                                        rest: isOn ? NX.chosenFill : .clear, radius: 7, padding: EdgeInsets()))
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A list header's tile, which opens the list's Icon & Colour beneath it.
struct ListAppearanceTile<Tile: View>: View {
    let list: TaskList
    @Binding var isPresented: Bool
    @ViewBuilder var tile: Tile

    @Environment(AppEnvironment.self) private var env

    var body: some View {
        Button { isPresented = true } label: { tile }
            // Over the tile's own fill, the hover deepens it.
            .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.05), radius: 12, padding: EdgeInsets()))
            .help("Icon & Colour")
            .accessibilityLabel("Icon & Colour")
            .accessibilityValue(ListIcon.title(for: list.glyph))
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                ListAppearancePicker(list: list).environment(env)
            }
    }
}
