//
//  OLElevation.swift
//  OpenlistiOS
//

import SwiftUI

/// The design's shadows and the dark theme's card ring. A CSS blur is
/// about twice a SwiftUI radius; shadows go on the background shape, never
/// the content, so text doesn't cast one.
enum OLShadow {
    /// `--shadow-card`.
    case card
    /// Less elevation for a screen with several cards in a row.
    case softCard
    /// `--shadow-float`: the dock, bulk bar and tray.
    case float
    /// `--shadow-fab`: the + and the primary work buttons.
    case fab
}

extension View {
    /// Casts one of the design's shadows, as each appearance draws it.
    func olShadow(_ shadow: OLShadow) -> some View {
        modifier(OLShadowModifier(shadow: shadow))
    }

    /// The dark theme's 1 pt `line` ring round a raised shape (`--card-ring`):
    /// a disc, a tile, a raised button.
    func olDarkRing<S: InsettableShape>(_ shape: S) -> some View {
        modifier(OLDarkRing(shape: shape))
    }

    /// A card, with the content clipped to its 16 pt corners. On a utility
    /// screen: `surface`, the card shadow, and in dark a 1 pt ring in `line`.
    /// On a dashboard (`OLScreen(mode: .dashboard)`): `card`, floating on the
    /// ground with no ring, and in light a soft shadow. Increase Contrast
    /// rings every card. A `fill` or `shadow` given wins over the mode's.
    func olCard(radius: CGFloat = OLMetrics.cardRadius, fill: Color? = nil, shadow: OLShadow? = nil) -> some View {
        modifier(OLCardModifier(radius: radius, fill: fill, shadow: shadow))
    }
}

private struct OLShadowModifier: ViewModifier {
    let shadow: OLShadow

    func body(content: Content) -> some View {
        switch shadow {
        case .card, .softCard, .fab:
            content.shadow(color: .black.opacity(0.03), radius: 0, y: 1.2)
        case .float:
            content.shadow(color: .black.opacity(0.22), radius: 16, y: 6)
        }
    }
}

private struct OLCardModifier: ViewModifier {
    let radius: CGFloat
    let fill: Color?
    let shadow: OLShadow?
    @Environment(\.olSurfaceMode) private var mode
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .clipShape(shape)
            .background { shape.fill(fill ?? mode.card).olShadow(shadow ?? .card) }
            .overlay {
                shape.strokeBorder(OL.line, lineWidth: contrast == .increased ? 1 : 1 / displayScale)
                    .allowsHitTesting(false)
            }
    }
}

private struct OLDarkRing<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.overlay {
            if scheme == .dark { shape.strokeBorder(OL.line, lineWidth: 1) }
        }
    }
}
