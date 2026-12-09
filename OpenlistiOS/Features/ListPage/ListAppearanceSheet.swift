//
//  ListAppearanceSheet.swift
//  OpenlistiOS
//

import SwiftUI

/// A list's appearance (`PhoneListStyle`): its cover with its mark and name,
/// the eleven list colours, and the ten symbols. A list is drawn as its
/// progress ring in its colour until a symbol is picked, which then takes
/// the ring's place in the same colour; picking the symbol on show again
/// goes back to the ring (PLAN.md, "List icons"). Emoji stay in the data
/// for older versions and other devices, but are neither drawn nor offered.
/// Each pick shows at once, one step with Undo.
struct ListAppearanceSheet: View {
    let list: TaskList
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dismiss) private var dismiss

    private static let symbolColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    var body: some View {
        let hex = list.accent.hex
        let symbol = OLListSymbol(icon: list.icon)
        let figures = library.figures(for: list, now: env.now, calendar: env.settings.calendar)
        let progress = figures.total > 0 ? Double(figures.total - figures.open) / Double(figures.total) : 0
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(list.displayTitle)
                    .font(.title2.weight(.bold))
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.olLink(strong: true))
            }
            .padding(.top, 18)
            .padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    cover(hex: hex, symbol: symbol, progress: progress)
                    OLEvenGrid(cell: 48, spacing: 8) {
                        ForEach(ListAccent.allCases) { accent in
                            let isOn = list.accent == accent
                            Button { env.actions.setAppearance(accent: accent, for: list) } label: {
                                OLColourSwatch(hex: accent.hex, isOn: isOn)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(OLPressStyle())
                            .accessibilityLabel(accent.title)
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                            .accessibilityIdentifier("appearance.colour.\(accent.rawValue)")
                        }
                    }
                    .olHaptic(.selection, trigger: list.accent)
                    LazyVGrid(columns: Self.symbolColumns, spacing: 10) {
                        ForEach(OLListSymbol.allCases) { option in
                            let isOn = symbol == option
                            Button {
                                // The symbol on show again: back to the ring.
                                env.actions.setAppearance(icon: isOn ? OLListSymbol.ring : option.systemName, for: list)
                            } label: {
                                SymbolCell(symbol: option, hex: hex, isOn: isOn)
                            }
                            .buttonStyle(OLPressStyle())
                            .accessibilityLabel("\(option.title) icon")
                            .accessibilityHint(isOn ? "Goes back to the ring" : "")
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                            .accessibilityIdentifier("appearance.symbol.\(option.rawValue)")
                        }
                    }
                    .olHaptic(.selection, trigger: list.icon)
                }
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicatorsFlash(onAppear: true)
            .accessibilityIdentifier("appearance.scroll")
        }
        .padding(.horizontal, 24)
        // Half the screen holds it; larger text takes the whole.
        .presentationDetents([.medium, .large])
        .olSheet()
    }

    /// The list's cover: its colour, its mark in white and its name.
    private func cover(hex: UInt32, symbol: OLListSymbol?, progress: Double) -> some View {
        let colour = OLColorPair.color(hex)
        return HStack(spacing: 10) {
            OLListMark(symbol: symbol, hex: 0xFFFFFF, progress: progress, size: 24)
            Text(list.displayTitle)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 48)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .bottomLeading)
        .background(LinearGradient(colors: [colour, colour.opacity(0.72)], startPoint: .topLeading,
                                   endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: 20, style: .continuous))
        .background(OL.card, in: .rect(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(list.displayTitle), \(list.accent.title)\(symbol.map { ", \($0.title)" } ?? "")")
        .accessibilityIdentifier("appearance.cover")
    }
}

/// A symbol to pick, on a well; the list's own on a wash of its colour, in
/// its colour.
private struct SymbolCell: View {
    let symbol: OLListSymbol
    let hex: UInt32
    let isOn: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let colour = OLColorPair.color(hex)
        Image(systemName: symbol.systemName)
            .font(.system(size: 19, weight: .medium))
            .foregroundStyle(isOn ? colour : OL.ink)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(isOn ? colour.opacity(0.14) : OL.sunken, in: shape)
            .contentShape(shape)
            .contentShape(.hoverEffect, shape)
    }
}
