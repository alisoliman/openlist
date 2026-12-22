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

    /// A card, with the content clipped to its corners (`OLMetrics.cardRadius`):
    /// the mode's card fill, flat on the ground. Increase Contrast rings every
    /// card. A `fill` or `shadow` given wins over the mode's.
    func olCard(radius: CGFloat = OLMetrics.cardRadius, fill: Color? = nil, shadow: OLShadow? = nil) -> some View {
        modifier(OLCardModifier(radius: radius, fill: fill, shadow: shadow))
    }
}

private struct OLShadowModifier: ViewModifier {
    let shadow: OLShadow
    @Environment(\.colorScheme) private var scheme

    /// The design canvas's shadows, in light only: a dark page has no light to
    /// cast them. Cards on the ground lie flat; the dock and toasts float
    /// (`0 14px 36px rgba(30,30,60,.12)`), the + more (`0 14px 30px
    /// rgba(17,18,20,.25)`). A CSS blur is about twice a SwiftUI radius.
    func body(content: Content) -> some View {
        let light = scheme != .dark
        switch shadow {
        case .card, .softCard:
            content
        case .float:
            content.shadow(color: OL.Pair.warmShadow.resolved(.light).opacity(light ? 0.12 : 0), radius: 18, y: 14)
        case .fab:
            content.shadow(color: OL.Pair.ink.resolved(.light).opacity(light ? 0.25 : 0), radius: 15, y: 14)
        }
    }
}

private struct OLCardModifier: ViewModifier {
    let radius: CGFloat
    let fill: Color?
    let shadow: OLShadow?
    @Environment(\.olSurfaceMode) private var mode
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .clipShape(shape)
            .background { shape.fill(fill ?? mode.card).olShadow(shadow ?? .card) }
            // Flat on the ground, as the canvas draws its cards; Increase
            // Contrast edges each with a hairline.
            .overlay {
                if contrast == .increased {
                    shape.strokeBorder(OL.line, lineWidth: 1).allowsHitTesting(false)
                }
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
