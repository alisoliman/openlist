//
//  PhoneWelcome.swift
//  OpenlistiOS
//

import SwiftUI

/// First launch (`PhoneWelcome`), once, on a library new to this device:
/// the Today ring filling to two thirds as it appears, "Just today.", what
/// waits elsewhere, three lines on how the app works rising in one after
/// another, and the ink Start, which hands over to Today. No import (owner,
/// 2026-12-10). Reduce Motion fades it all in, the ring already filled.
struct PhoneWelcome: View {
    let start: () -> Void
    @Environment(\.olStyle) private var style
    @State private var shown = false

    /// The three lines: a glyph and its words.
    private static let lines: [(glyph: Glyph, text: String)] = [
        (.symbol("mic"), "Type or say it. Dates and lists fill in."),
        (.ring, "The ring fills as you finish."),
        (.symbol("tray"), "Inbox catches the rest."),
    ]

    private enum Glyph {
        case symbol(String)
        case ring
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Under Reduce Motion it's there filled, rather than popping full.
                OLProgressGlyph(progress: Self.ringShare, drawsIn: !style.reduceMotion, line: 5)
                    .foregroundStyle(OL.ink)
                    .frame(width: 120, height: 120)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 70)
                    .accessibilityHidden(true)
                Text("Just today.")
                    .font(.system(.largeTitle, weight: .bold))
                    .tracking(-0.85)
                    .foregroundStyle(OL.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 44)
                    .modifier(Rise(order: 0, shown: shown))
                Text("Everything else waits in its list until it’s needed.")
                    .font(.body)
                    .foregroundStyle(OL.muted)
                    .lineSpacing(6)
                    .padding(.top, 10)
                    .modifier(Rise(order: 1, shown: shown))
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(Self.lines.indices, id: \.self) { index in
                        line(Self.lines[index])
                            .modifier(Rise(order: index + 2, shown: shown))
                    }
                }
                .padding(.top, 34)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, OLMetrics.gutter + OLMetrics.contentInset)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Start", action: start)
                .buttonStyle(.olPill(.ink, height: 56, block: true, font: .body.weight(.semibold)))
                .accessibilityIdentifier("welcome.start")
                .padding(.horizontal, OLMetrics.gutter)
                .padding(.top, 12)
                // 40 pt over the screen's edge, as the artboard sets it.
                .padding(.bottom, 6)
                // What scrolls under it at the largest sizes fades out first.
                .background {
                    LinearGradient(stops: [.init(color: OL.ground.opacity(0), location: 0),
                                           .init(color: OL.ground, location: 0.35)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom)
                }
                .modifier(Rise(order: 5, shown: shown))
        }
        .frame(maxWidth: OLMetrics.paperWidth)
        .frame(maxWidth: .infinity)
        .background(OLGround().ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.welcome")
        .onAppear { shown = true }
    }

    /// The ring's two thirds, as the artboard and the app icon fill it.
    static let ringShare = 0.62

    private func line(_ line: (glyph: Glyph, text: String)) -> some View {
        HStack(spacing: 14) {
            Group {
                switch line.glyph {
                case let .symbol(name):
                    Image(systemName: name).font(.system(size: 17, weight: .medium))
                case .ring:
                    OLProgressGlyph(progress: 0.44).frame(width: 18, height: 18)
                }
            }
            .foregroundStyle(OL.ink)
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
            Text(line.text)
                .font(.subheadline)
                .foregroundStyle(OL.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Each part rises 12 pt and fades in, a beat after the one before;
    /// under Reduce Motion it only fades, all at once.
    private struct Rise: ViewModifier {
        let order: Int
        let shown: Bool
        @Environment(\.olStyle) private var style

        func body(content: Content) -> some View {
            content
                .opacity(shown ? 1 : 0)
                .offset(y: shown || style.reduceMotion ? 0 : 12)
                .animation(style.reduceMotion ? OLStyle.crossFade
                           : OLStyle.smooth.delay(0.25 + Double(order) * 0.07), value: shown)
        }
    }
}
