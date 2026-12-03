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

/// The design DNA's card: a self-contained snapshot, 16 pt corners and 18 pt
/// inside, stacked 10 pt apart (`OLCardStack`). Use cards where a screen's
/// content is heterogeneous (a dashboard, a summary, a detail's sections);
/// keep rows for homogeneous lists, where card→row marks a level deeper.
///
///     OLCard {
///         OLModuleLabel("Focus", symbol: "timer")
///         OLHeroMetric(42, unit: "min", label: "of 90 planned")
///     }
///     OLCard(.gradient(PhoneTab.work.identity)) { … }
struct OLCard<Content: View>: View {
    enum Style: Hashable {
        /// The mode's card: `OL.surface` on a utility page, `OL.card` on a
        /// dashboard.
        case plain
        /// `.regularMaterial`, for a card over a gradient or poster that
        /// should show through (glass on gradient). Opaque under Reduce
        /// Transparency, as the system's materials are.
        case material
        /// A mesh gradient of one of the app's own set's colours and its
        /// neighbours (Fitness+ plan cards). Ink reads on every point of it.
        case gradient(OLCollectionColor)
        /// The brand's mesh: the two collection colours either side of the
        /// seed's honey.
        case brand
    }

    var style: Style
    var padding: CGFloat
    var spacing: CGFloat
    @ViewBuilder var content: Content
    @Environment(\.colorSchemeContrast) private var contrast

    init(_ style: Style = .plain, padding: CGFloat = OLMetrics.cardPadding, spacing: CGFloat = 8,
         @ViewBuilder content: () -> Content) {
        self.style = style
        self.padding = padding
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: OLMetrics.cardRadius, style: .continuous)
        let inner = VStack(alignment: .leading, spacing: spacing) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .foregroundStyle(OL.ink)
        switch style {
        case .plain:
            inner.olCard()
        case .material:
            inner
                .background(.regularMaterial, in: shape)
                .overlay { if contrast == .increased { shape.strokeBorder(OL.line, lineWidth: 1) } }
        case .gradient(let colour):
            inner
                .background { OLMeshFill(colour) }
                .clipShape(shape)
                .overlay { if contrast == .increased { shape.strokeBorder(OL.line, lineWidth: 1) } }
        case .brand:
            inner
                .background { OLMeshFill.brand }
                .clipShape(shape)
                .overlay { if contrast == .increased { shape.strokeBorder(OL.line, lineWidth: 1) } }
        }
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

// MARK: - Mesh

/// A 3×3 `MeshGradient` of three tones, flowing from the top leading corner
/// (`light`) through `base` to the bottom trailing one (`deep`), blended in a
/// perceptual space so it never muddies between them. Each tone is a fill
/// ink reads on, so words do anywhere on it. Static: nothing drifts.
struct OLMeshFill: View {
    let light: Color
    let base: Color
    let deep: Color

    init(light: Color, base: Color, deep: Color) {
        self.light = light
        self.base = base
        self.deep = deep
    }

    /// One of the app's own set's colours between its collection neighbours.
    init(_ colour: OLCollectionColor) {
        self.init(light: colour.next.fill, base: colour.fill, deep: colour.previous.fill)
    }

    /// The seed's two neighbours: amber into gold.
    static var brand: OLMeshFill {
        OLMeshFill(light: OL.collection[3].fill, base: OL.collection[3].fill, deep: OL.collection[2].fill)
    }

    var body: some View {
        MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.5, 0], [1, 0],
            [0, 0.5], [0.58, 0.42], [1, 0.5],
            [0, 1], [0.5, 1], [1, 1],
        ], colors: [
            light, light, base,
            light, base, base,
            base, deep, deep,
        ], colorSpace: .perceptual)
        .accessibilityHidden(true)
    }
}
