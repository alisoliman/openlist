//
//  LibraryFailureScreen.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

/// What the app shows when the library can't be opened. Never an empty
/// library in its place: one saved over it, or synced up, would lose the real
/// one. Try again opens it afresh; restoring from a backup is on the Mac,
/// and the advice under it says so.
///
/// 0.5 s: the shape of a library (ghost rows) under a warning disc, a serif
/// line saying what happened, and one filled honey Try again. Someone who
/// finds their lists won't open is worried they're gone; the ghost rows say
/// the library is still there, the first line under the title says it's
/// untouched, and the one filled button is the way back in (the design
/// DNA's skeleton state and its button hierarchy).
struct LibraryFailureScreen: View {
    let message: String
    /// How many times Try again has failed, each felt and heard as it does.
    var failedRetries = 0
    /// Opens the library again, which takes this screen's place once it opens.
    let retry: () -> Void
    @ScaledMetric(relativeTo: .title) private var discSize: CGFloat = 64

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                page
                    // Centred while it fits; at the largest text sizes it scrolls.
                    .frame(maxWidth: .infinity, minHeight: viewport.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(OL.canvas.ignoresSafeArea())
        .tint(OL.accent)
        .sensoryFeedback(.error, trigger: failedRetries)
        .onChange(of: failedRetries) {
            AccessibilityNotification.Announcement("Openlist still can’t open your library").post()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.libraryFailure")
    }

    private var page: some View {
        VStack(spacing: 0) {
            library
                .padding(.bottom, 28)
            OLTitle("Openlist can’t open your library", size: 30, lineHeight: 34, style: .title)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            VStack(spacing: 8) {
                Text("Your lists are untouched.")
                    .font(OLFont.rowTitleStrong)
                    .foregroundStyle(OL.ink)
                Text(message.isEmpty ? "Something went wrong opening your lists." : message)
                    .font(OLFont.note)
                    .foregroundStyle(OL.muted)
                    .textSelection(.enabled)
            }
            .multilineTextAlignment(.center)
            .padding(.top, 12)
            Button(action: retry) {
                Text("Try again").frame(maxWidth: .infinity)
            }
            .olPrimaryButton(block: true)
                .accessibilityIdentifier("libraryFailure.retry")
                .padding(.top, 28)
            Text(Self.advice(device: UIDevice.current.model))
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
                .multilineTextAlignment(.center)
                .padding(.top, 16)
        }
        .frame(maxWidth: 380)
        .padding(.horizontal, OLMetrics.gutter)
        .padding(.vertical, 40)
    }

    /// What to do if Try again keeps failing, on this device: restart it;
    /// backups are made and restored only by Openlist on a Mac, so say so
    /// rather than point at a restore this device doesn't have.
    static func advice(device: String) -> String {
        "If this keeps happening, restart your \(device) and try again. "
            + "Backups are restored with Openlist on a Mac, in Settings\u{00A0}›\u{00A0}Data."
    }

    /// Three ghost rows in a card, still and grey, with the warning disc
    /// over its top edge: the library's shape, waiting.
    private var library: some View {
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { index in
                HStack(spacing: 12) {
                    Circle()
                        .strokeBorder(OL.line, lineWidth: 1.5)
                        .frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule().fill(OL.sunken).frame(width: [170, 120, 150][index], height: 9)
                        Capsule().fill(OL.sunken.opacity(0.6)).frame(width: [80, 64, 96][index], height: 7)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(height: 50)
                .overlay(alignment: .bottom) {
                    if index < 2 { Rectangle().fill(OL.line).frame(height: 1).padding(.leading, 50) }
                }
            }
        }
        .padding(.top, discSize / 2)
        .olCard()
        .overlay(alignment: .top) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: discSize * 0.4, weight: .semibold))
                .foregroundStyle(OL.danger)
                .frame(width: discSize, height: discSize)
                .background(OL.dangerSoft, in: .circle)
                .overlay { Circle().strokeBorder(OL.canvas, lineWidth: 4) }
                .offset(y: -discSize / 2)
        }
        .padding(.top, discSize / 2)
        .accessibilityHidden(true)
    }
}

#if DEBUG
/// A library that won't open, for review sessions: `OpenlistLibraryFailure`
/// names why (Debug builds only).
struct ReviewLibraryFailure: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }

    static var requested: ReviewLibraryFailure? {
        guard ReviewSession.identifier != nil,
              let reason = ProcessInfo.processInfo.environment["OpenlistLibraryFailure"], !reason.isEmpty else { return nil }
        return ReviewLibraryFailure(reason: reason)
    }
}
#endif
