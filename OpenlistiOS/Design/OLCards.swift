//
//  OLCards.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C28 Empty state

/// What a screen shows while its content is still on its way: a native
/// spinner and a line of text, where its empty state would be.
struct OLLoadingState: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(title)
                .font(OLFont.note)
                .foregroundStyle(OL.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, OLMetrics.groupGap)
        .accessibilityElement(children: .combine)
        .olCenteredOnPage()
    }
}

/// A screen with nothing to show (a task that's gone): a 56 pt disc with the
/// screen's glyph, grey unless it means something (a list's colour, a done
/// tick's green), a title, a line of text and an action. A
/// `checkmark` is the design's own tick, 24 pt at a 2.4 stroke.
struct OLEmptyState: View {
    let symbol: String
    var tint: Color = OL.muted
    /// A flat disc in this colour, as Triage's finished tick, instead of the
    /// raised surface one.
    var fill: Color?
    let title: String
    var message: String?
    var actionTitle: String?
    var action: (() -> Void)?
    @Environment(\.olStyle) private var style
    @State private var hasAppeared = false

    var body: some View {
        VStack(spacing: 10) {
            glyph
                .frame(width: 56, height: 56)
                .background {
                    if let fill { Circle().fill(fill) } else { Circle().fill(OL.surface).olShadow(.card).olDarkRing(Circle()) }
                }
                .accessibilityHidden(true)
            OLTitle(title, size: 28, style: .title)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
            if let message {
                Text(message)
                    .font(OLFont.note)
                    .foregroundStyle(OL.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 250)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.olLink())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 40)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var glyph: some View {
        // An empty screen is usually a finished one: its glyph greets it,
        // the tick drawing itself in and a symbol giving a small bounce.
        if symbol == "checkmark" {
            OLTick()
                .trim(from: 0, to: hasAppeared || style.reduceMotion ? 1 : 0)
                .stroke(tint, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                .frame(width: 24, height: 24)
                .onAppear {
                    withAnimation(style.animation(OLStyle.progress)) { hasAppeared = true }
                }
        } else {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(tint)
        }
    }
}

/// What couldn't be read, in the place of what a screen would show: why, in
/// a line, and Try again. Never an empty state, which would say there's
/// nothing there.
struct OLLoadFailure: View {
    let message: String
    let retry: () -> Void

    init(_ message: String, retry: @escaping () -> Void) {
        self.message = message
        self.retry = retry
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(message)
                .font(OLFont.note)
                .foregroundStyle(OL.muted)
                .multilineTextAlignment(.center)
            Button("Try again", action: retry).buttonStyle(.olLink())
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}
