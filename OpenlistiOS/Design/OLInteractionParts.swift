//
//  OLInteractionParts.swift
//  OpenlistiOS
//

import SwiftUI

// The 2030 canvas's page-wide gestures: pulling a page down for search
// (`PhoneSearch`) and drawing a finger down its right edge to select
// (`PhoneSelect`).

// MARK: - Pull down to search

/// A page that opens search when pulled down past its top: what opens it.
struct OLPullToSearch {
    let open: @MainActor () -> Void
}

extension EnvironmentValues {
    @Entry var olPullToSearch: OLPullToSearch?
}

extension View {
    /// Pulling this page down past its top opens search (`PhoneSearch`).
    func olPullToSearch(_ open: @escaping @MainActor () -> Void) -> some View {
        environment(\.olPullToSearch, OLPullToSearch(open: open))
    }
}

/// The pull itself, on a page's scroll: the search field stretches in over
/// the gap the pull opens, a tick at the threshold, and letting go past it
/// opens search, which focuses its field.
struct PullToSearch: ViewModifier {
    @Binding var pull: CGFloat
    let open: (@MainActor () -> Void)?
    @Environment(\.olStyle) private var style

    /// How far to pull before letting go searches.
    static let threshold: CGFloat = 48

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, -(geometry.contentOffset.y + geometry.contentInsets.top)).rounded()
            } action: { _, new in
                guard open != nil else { return }
                pull = new
            }
            .onScrollPhaseChange { old, new in
                guard let open, old == .interacting, new != .interacting, pull >= Self.threshold else { return }
                open()
            }
            .overlay(alignment: .top) {
                if open != nil, pull > 6 { OLPullField(pull: pull, threshold: Self.threshold) }
            }
            .olHaptic(.selection, trigger: pull >= Self.threshold) { old, new in !old && new }
    }
}

/// The search field as it stretches in: a circle with the glass that
/// widens into the field as the pull nears the threshold, in the gap over
/// the page's top.
private struct OLPullField: View {
    let pull: CGFloat
    let threshold: CGFloat
    @Environment(\.olStyle) private var style

    var body: some View {
        let progress = min(1, pull / threshold)
        GeometryReader { proxy in
            let full = max(44, proxy.size.width - OLMetrics.gutter * 2)
            let width = style.reduceMotion ? full : 44 + (full - 44) * progress
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(OL.muted)
                if progress > 0.6 {
                    Text("Search")
                        .font(.body)
                        .foregroundStyle(OL.muted)
                        .lineLimit(1)
                        .transition(.opacity)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 14)
            .frame(width: width, height: 44, alignment: progress > 0.6 ? .leading : .center)
            .background {
                Capsule(style: .continuous)
                    .fill(OL.card)
                    .shadow(color: OL.Pair.warmShadow.color.opacity(0.08), radius: 7, y: 4)
            }
            .frame(maxWidth: .infinity)
            .offset(y: max(0, (pull - 44) / 2))
            .opacity(style.reduceMotion ? (pull >= threshold * 0.5 ? 1 : 0) : min(1, pull / 36))
            .animation(style.fading(OLStyle.press), value: progress > 0.6)
        }
        .frame(height: max(44, pull))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Selecting down the right edge

/// The right edge of a page selecting: a finger drawn down it picks each
/// row it passes, with a tick each; a tap there picks or drops the row.
struct OLSelectionEdge: View {
    let selection: PhoneSelection
    @State private var picks = 0
    @State private var moved = false

    /// Clear of the page's bar and title.
    static let top: CGFloat = 104

    var body: some View {
        Color.clear
            .frame(width: 44)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .padding(.top, Self.top)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    if abs(value.translation.height) > 6 { moved = true }
                    guard moved, let id = selection.row(at: value.location.y) else { return }
                    if selection.pick(id) { picks += 1 }
                }
                .onEnded { value in
                    defer { moved = false }
                    guard !moved, let id = selection.row(at: value.location.y) else { return }
                    selection.toggle(id)
                    picks += 1
                })
            .olHaptic(.selection, trigger: picks)
            .accessibilityHidden(true)
    }
}
