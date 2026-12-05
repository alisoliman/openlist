//
//  OLSurfaces.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - Surface modes

/// The design DNA's two modes (ios-taste, references/apple-design-dna.md),
/// which set a screen's page and the card drawn on it. `OLScreen(mode:)`
/// sets it for everything inside; `olCard()` and `OLCard` read it.
enum OLSurfaceMode: Hashable, Sendable {
    /// Monitoring and progress (Fitness): figures, rings and charts in cards
    /// floating on a near-black `OL.ground` in dark, `OL.card` fills with no
    /// ring. Working, Activity, a summary of the day.
    case dashboard
    /// Finding, managing and organising (Contacts): rows and cards on
    /// `OL.surface` over `OL.canvas`, the cream paper in light. Lists, a
    /// list, a task, Settings, Trash.
    case utility

    /// The page behind everything. In dark both modes share the near-black
    /// ground (`canvas` is `ground` there), so moving between screens never
    /// changes it; the cards tell the modes apart.
    var page: Color { self == .dashboard ? OL.ground : OL.canvas }
    /// A card on that page.
    var card: Color { self == .dashboard ? OL.card : OL.surface }
}

extension EnvironmentValues {
    /// The screen's mode, which `OLScreen` sets.
    @Entry var olSurfaceMode: OLSurfaceMode = .utility
}

// MARK: - Cards

/// A charcoal panel with a single hairline around its content.
struct OLCard<Content: View>: View {
    var padding: CGFloat
    var spacing: CGFloat
    @ViewBuilder var content: Content

    init(padding: CGFloat = OLMetrics.cardPadding, spacing: CGFloat = 8,
         @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .foregroundStyle(OL.ink)
            .olCard()
    }
}

/// Cards stacked the DNA's 10 pt apart, lazily.
struct OLCardStack<Content: View>: View {
    @ViewBuilder var content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: OLMetrics.cardGap) { content }
    }
}

/// Half-width modules in pairs, as Weather's grid: two columns 10 pt apart,
/// one at accessibility text sizes. A card that needs the width spans it by
/// sitting outside the grid.
struct OLCardGrid<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        let column = GridItem(.flexible(), spacing: OLMetrics.cardGap, alignment: .top)
        LazyVGrid(columns: dynamicTypeSize.isAccessibilitySize ? [column] : [column, column],
                  spacing: OLMetrics.cardGap) { content }
    }
}

/// A module's label (Weather's anatomy: icon and LABEL, then the hero value,
/// its visualisation, and a sentence saying what it means): a small glyph and
/// small capitals in `muted`, or in the set's colour when given.
struct OLModuleLabel: View {
    let title: String
    var symbol: String?
    var tint: Color = OL.muted

    init(_ title: String, symbol: String? = nil, tint: Color = OL.muted) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(title)
        }
        .font(OLFont.unit)
        .foregroundStyle(tint)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
