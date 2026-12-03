//
//  OLListsParts.swift
//  OpenlistiOS
//

import SwiftUI

// Session C's parts for Lists, a list's page and its Icon & colour
// (docs/design/ios-taste/C.md): the shelf card, the poster header and its
// glass controls, the progress card, the live preview and the swatch.
// Candidates for the foundation once another screen needs them.

// MARK: - A person's colour, readable

/// A list's colour (`ListAccent.hex`, kept as chosen) moved until it reads
/// at 4.5:1 (7:1 with Increase Contrast) on every surface, for figures,
/// bars and glyphs; worked out once per colour.
enum OLAccentTone {
    private static var pairs: [UInt32: OLColorPair] = [:]

    static func readablePair(_ hex: UInt32) -> OLColorPair {
        if let pair = pairs[hex] { return pair }
        let pair = OLColorPair.readable(hex)
        pairs[hex] = pair
        return pair
    }

    static func readable(_ hex: UInt32) -> Color { readablePair(hex).color }
    static func readable(_ accent: ListAccent) -> Color { readable(accent.hex) }

    /// A colour's palest poster tone, which follows the appearance: a well
    /// in the list's own hue.
    static func pale(_ hex: UInt32) -> Color { OLColorPair.posterTone(hex, tier: 1).color }
}

// MARK: - The shelf card (Lists)

/// What a list card says under its figure, Weather's sentence: the most
/// pressing fact about the list.
struct OLListNote: Equatable {
    enum Tone: Equatable { case muted, late, done }
    let text: String
    var tone: Tone = .muted

    var symbol: String? {
        switch tone {
        case .late: "exclamationmark.circle.fill"
        case .done: "checkmark.circle.fill"
        case .muted: nil
        }
    }

    var color: Color {
        switch tone {
        case .late: OL.danger
        case .done: OL.successText
        case .muted: OL.muted
        }
    }
}

/// A list on Lists' shelf: a band of its own colour (a miniature of its
/// page's poster) with its emoji on a glass disc over the band's edge, its
/// name, its open count large in its colour, a bar of how far through it
/// is, and one line saying what's most pressing. One VoiceOver element: the
/// name, then "7 open"; the rest as custom content.
struct OLListShelfCard: View {
    let title: String
    let icon: String
    let hex: UInt32
    let open: Int
    let total: Int
    /// "7 open", "All done" or "Empty": what VoiceOver reads after the name.
    let detail: String
    var note: OLListNote?
    var shadow: OLShadow? = nil
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var bandHeight: CGFloat = 48

    private static let monogram: CGFloat = 44

    var body: some View {
        let tint = OLAccentTone.readable(hex)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                OLPosterBackground(accent: hex, height: min(bandHeight, 64))
                    .overlay(alignment: .bottomLeading) {
                        monogram
                            .offset(y: Self.monogram / 2)
                            .padding(.leading, 14)
                    }
                    .zIndex(1)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(OLFont.rowTitleStrong)
                        .foregroundStyle(OL.ink)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(open, format: .number)
                            .font(OLFont.stat)
                            .foregroundStyle(tint)
                            .contentTransition(.numericText(value: Double(open)))
                        Text("open")
                            .font(OLFont.unit)
                            .foregroundStyle(OL.muted)
                    }
                    OLProgressBar(value: total == 0 ? 0 : Double(total - open) / Double(total), tint: tint, height: 5)
                        .accessibilityHidden(true)
                    if let note {
                        Label {
                            Text(note.text)
                        } icon: {
                            if let symbol = note.symbol { Image(systemName: symbol) }
                        }
                        .labelStyle(OLCompactLabelStyle())
                        .font(OLFont.meta)
                        .foregroundStyle(note.color)
                        .padding(.top, 2)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, Self.monogram / 2 + 8)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .olCard(shadow: shadow)
            .contentShape(.rect(cornerRadius: OLMetrics.cardRadius))
            .contentShape(.hoverEffect, .rect(cornerRadius: OLMetrics.cardRadius, style: .continuous))
        }
        .buttonStyle(OLPressStyle(scale: 0.97, hover: .lift))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(detail)
        .accessibilityCustomContent("Done", "\(total - open) of \(total)", importance: total == 0 ? .default : .high)
        .accessibilityCustomContent("Status", note?.text ?? "")
    }

    @ViewBuilder private var monogram: some View {
        if ListIcon.isSymbolName(icon) {
            OLGlassMonogram(symbol: icon, accent: hex, size: Self.monogram)
        } else {
            OLGlassMonogram(icon.isEmpty ? "📋" : icon, accent: hex, size: Self.monogram)
        }
    }
}

/// A label with its glyph tight against its words.
struct OLCompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

// MARK: - Poster header (a list's page)

/// The top of a thing's page when the screen becomes the thing (ios-taste,
/// Contacts): `OLPosterBackground` behind `content` and the top bar it
/// holds, full-bleed, fading into the page below so the cards under it rise
/// out of the colour rather than meet an edge. Above the screen's top, where
/// only a pull down shows it, the mesh's top edge carries on flat: the mesh
/// is drawn only where it's seen, which keeps the page cheap to snapshot as
/// the app goes to the background.
struct OLPosterHeader<Content: View>: View {
    let hex: UInt32
    /// How far below the header the colour fades out.
    var fade: CGFloat = 120
    @ViewBuilder var content: Content
    @Environment(\.olSurfaceMode) private var mode
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    /// How far above the screen's top the colour reaches.
    private static var overscroll: CGFloat { 800 }

    init(hex: UInt32, fade: CGFloat = 120, @ViewBuilder content: () -> Content) {
        self.hex = hex
        self.fade = fade
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .background {
                // The mesh's top row: its palest tone, then its middle one.
                let tones = OLPosterBackground.tones(hex).map { $0.resolved(scheme, contrast: contrast) }
                VStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: tones[1], location: 0), .init(color: tones[1], location: 0.5),
                                           .init(color: tones[2], location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(height: Self.overscroll)
                    OLPosterBackground(accent: hex)
                        .overlay(alignment: .bottom) {
                            LinearGradient(colors: [mode.page.opacity(0), mode.page], startPoint: .top, endPoint: .bottom)
                                .frame(height: fade * 1.6)
                        }
                }
                .containerRelativeFrame(.horizontal)
                .padding(.top, -Self.overscroll)
                .padding(.bottom, -fade)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

/// "< Lists" on a poster: ink on a glass capsule, since the honey link of
/// other screens doesn't hold its contrast on every list's colour.
/// VoiceOver hears where it goes.
struct OLGlassBackButton: View {
    let title: String
    let action: () -> Void
    /// The chevron grows with the title beside it.
    @ScaledMetric(relativeTo: .body) private var chevron: CGFloat = 17

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: "chevron.left")
                    .font(.system(size: chevron, weight: .semibold))
                Text(title.count > OLBackButton.longestTitle ? "Back" : title)
                    .lineLimit(1)
            }
            .font(OLFont.link)
            .foregroundStyle(OL.ink)
            .padding(.leading, 12)
            .padding(.trailing, 16)
            .frame(minHeight: 44)
            .glassEffect(.regular.interactive(), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(OLPressStyle(scale: 0.96))
        .accessibilityLabel("Back to \(title)")
    }
}

/// A top-bar glyph on a poster: ink on a 44 pt glass disc. The label of a
/// `Button` or `Menu`. The glyph grows with the text, as the back button's
/// words beside it do, to half again its size; the disc grows around it.
struct OLGlassCircle: View {
    let symbol: String
    @ScaledMetric(relativeTo: .body) private var glyph: CGFloat = 18

    init(_ symbol: String) { self.symbol = symbol }

    var body: some View {
        let size = min(glyph, 30)
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(OL.ink)
            .frame(width: size + 26, height: size + 26)
            .glassEffect(.regular.interactive(), in: .circle)
            .contentShape(.circle)
            .contentShape(.hoverEffect, .circle)
    }
}

// MARK: - Progress

/// A list's progress on its poster, as a glass card: the open count large
/// ("7 open", or "All done" or "Empty" in its place), how many of all are
/// done, and a bar in the list's colour. The figure is one VoiceOver
/// element, read as it shows.
struct OLListProgressCard: View {
    let open: Int
    let total: Int
    let hex: UInt32
    var archived = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let done = total - open
        OLCard(.material, padding: 16, spacing: 10) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            layout {
                figure
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if total > 0 {
                    Text("\(done) of \(total) done")
                        .font(OLFont.meta.monospacedDigit())
                        .foregroundStyle(OL.ink)
                        .contentTransition(.numericText(value: Double(done)))
                }
            }
            OLProgressBar(value: total == 0 ? 0 : Double(done) / Double(total), tint: OLAccentTone.readable(hex),
                          track: OLAccentTone.pale(hex), height: 6)
                .accessibilityHidden(true)
            if archived {
                Label("Archived", systemImage: "archivebox")
                    .labelStyle(OLCompactLabelStyle())
                    .font(OLFont.meta)
                    .foregroundStyle(OL.ink)
            }
        }
    }

    @ViewBuilder private var figure: some View {
        if open > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(open, format: .number)
                    .font(OLFont.stat)
                    .contentTransition(.numericText(value: Double(open)))
                Text("open").font(OLFont.unit)
            }
            .foregroundStyle(OL.ink)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(open) open")
            .accessibilityAddTraits(.isStaticText)
        } else {
            Label {
                Text(total == 0 ? "Empty" : "All done")
            } icon: {
                Image(systemName: total == 0 ? "circle.dashed" : "checkmark.circle.fill")
                    .foregroundStyle(total == 0 ? OL.ink : OL.success)
            }
            .labelStyle(OLCompactLabelStyle())
            .font(OLFont.statSmall)
            .foregroundStyle(OL.ink)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(total == 0 ? "Empty" : "All done")
            .accessibilityAddTraits(.isStaticText)
        }
    }
}

// MARK: - Icon & colour

/// The list's poster in miniature, live as its colour and emoji change:
/// what the page will look like, before leaving the sheet.
struct OLListPosterPreview: View {
    let title: String
    let icon: String
    let hex: UInt32
    @Environment(\.olStyle) private var style

    var body: some View {
        VStack(spacing: 10) {
            Group {
                if ListIcon.isSymbolName(icon) {
                    OLGlassMonogram(symbol: icon, accent: hex, size: 76)
                } else {
                    OLGlassMonogram(icon.isEmpty ? "📋" : icon, accent: hex, size: 76)
                }
            }
            .id(icon)
            .transition(.opacity)
            OLTitle(title, size: 26, lineHeight: 30, style: .title2)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background { OLPosterBackground(accent: hex) }
        .clipShape(.rect(cornerRadius: OLMetrics.cardRadius, style: .continuous))
        .animation(style.animation(.easeOut(duration: 0.25)), value: hex)
        .animation(style.animation(.easeOut(duration: 0.2)), value: icon)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview")
        .accessibilityValue(title)
    }
}

/// A colour to pick: a 36 pt disc of the colour as chosen, in a 44 pt
/// target. The picked one is ringed and holds a tick, so it reads without
/// telling colours apart.
struct OLColourSwatch: View {
    let hex: UInt32
    let isOn: Bool

    var body: some View {
        // White or ink on the colour, whichever reads.
        let tick: Color = OLColorMath.contrast(hex, 0xFFFFFF) >= 3 ? .white : OLColorPair.color(0x1A1A1A)
        Circle()
            .fill(OLColorPair.color(hex))
            .frame(width: 36, height: 36)
            .overlay {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(tick)
                }
            }
            .overlay {
                Circle().strokeBorder(OL.ink, lineWidth: 2.5).padding(-5).opacity(isOn ? 1 : 0)
            }
            .frame(width: 48, height: 48)
            .contentShape(.circle)
            .contentShape(.hoverEffect, .circle)
    }
}
