//
//  PhonePlusDrag.swift
//  OpenlistiOS
//

import Observation
import SwiftUI

/// The + dragged onto the page (`PhoneMagicPlus`): held, it lifts; it
/// follows the finger, and the page's rows part where the task would go,
/// an insertion line with a dashed ring in the gap; dropped there, New task
/// opens to add it in place, on a list's left edge a heading. Over "Drop for
/// Inbox" it adds to the Inbox. Let go anywhere else, it springs home.
@Observable
@MainActor
final class PhonePlusDrag {
    /// Where a dropped + adds.
    enum Target: Equatable {
        /// Between rows of a page (`scope`), above `before` (nil at the end)
        /// and below `after` (nil at the top); a heading on a list's left edge.
        case gap(scope: String, before: UUID?, after: UUID?, heading: Bool)
        /// "Drop for Inbox".
        case inbox
    }

    /// Held: the + is up.
    private(set) var isLifted = false
    /// Where the finger has it, in the window, while it's dragged.
    private(set) var location: CGPoint?
    private(set) var target: Target?
    /// Springing home after a drop elsewhere.
    private(set) var isReturning = false
    /// Where the + rests, and where "Drop for Inbox" is, in the window.
    @ObservationIgnored var home: CGRect = .zero
    @ObservationIgnored var inboxZone: CGRect = .zero

    var isDragging: Bool { location != nil }

    /// How tall the gap the rows part to is.
    nonisolated static let gap: CGFloat = 52
    /// How near a list page's left edge a drop makes a heading.
    nonisolated static let headingEdge: CGFloat = 44
    /// Over an empty page, below its bar and title.
    nonisolated static let emptyPageTop: CGFloat = 160

    func lift() {
        isLifted = true
        isReturning = false
    }

    /// The + at `point`, over the page whose rows are `rows` (top to
    /// bottom, in the window) as `scope`; `headings` when it's a list's page.
    func move(to point: CGPoint, scope: String?, rows: [(id: UUID, frame: CGRect)], headings: Bool) {
        location = point
        if inboxZone.insetBy(dx: -8, dy: -8).contains(point) {
            target = .inbox
            return
        }
        guard let scope else {
            target = nil
            return
        }
        // An empty page takes it anywhere over its body, under its title:
        // the first task, or on a list's left edge, its first heading.
        guard let first = rows.first, let last = rows.last else {
            let overPage = point.y > Self.emptyPageTop && point.y < home.minY - 40
            target = overPage ? .gap(scope: scope, before: nil, after: nil,
                                     heading: headings && point.x < Self.headingEdge) : nil
            return
        }
        guard point.y > first.frame.minY - 60, point.y < last.frame.maxY + 90 else {
            target = nil
            return
        }
        // Where the gap is now: the rows under it have moved down by it, so
        // they're read where they were, and it doesn't jump back and forth.
        var current: Int?
        if case let .gap(gapScope, before, after, _) = target, gapScope == scope {
            current = before.flatMap { id in rows.firstIndex { $0.id == id } }
                ?? after.flatMap { id in rows.firstIndex { $0.id == id }.map { $0 + 1 } }
        }
        let index = Self.gapIndex(for: point.y, rows: rows.map(\.frame), current: current)
        let heading = headings && point.x < Self.headingEdge
        target = .gap(scope: scope, before: index < rows.count ? rows[index].id : nil,
                      after: index > 0 ? rows[index - 1].id : nil, heading: heading)
    }

    /// Which gap `y` falls in among rows `frames`, the gap open at `current`.
    nonisolated static func gapIndex(for y: CGFloat, rows frames: [CGRect], current: Int?) -> Int {
        for (index, frame) in frames.enumerated() {
            let shift = current.map { index >= $0 ? gap : 0 } ?? 0
            if frame.midY - shift > y { return index }
        }
        return frames.count
    }

    /// Let go: where it adds, if anywhere; the + goes home either way.
    func drop() -> Target? {
        let target = self.target
        settle(animated: target == nil)
        return target
    }

    /// Back home: springing there from where it was let go, or at once.
    func settle(animated: Bool = true) {
        target = nil
        isLifted = false
        guard animated, location != nil else {
            location = nil
            return
        }
        isReturning = true
        location = CGPoint(x: home.midX, y: home.midY)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(380))
            guard let self, self.isReturning else { return }
            self.isReturning = false
            self.location = nil
        }
    }
}

/// The insertion line in the rows' gap (`PhoneMagicPlus`): a dashed ring
/// where the task's ring will be and a 2 pt ink line; for a heading, the
/// word and a heavier line.
struct OLInsertionLine: View {
    var heading = false

    var body: some View {
        HStack(spacing: 14) {
            if heading {
                Text("Heading")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(OL.ink)
            } else {
                Circle()
                    .strokeBorder(OL.lineStrong, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .frame(width: 24, height: 24)
            }
            Capsule().fill(OL.ink).frame(height: heading ? 3 : 2)
        }
        .frame(height: PhonePlusDrag.gap)
        .accessibilityHidden(true)
    }
}

/// A row's place under the dragged +: the gap opens above it (or below the
/// last), the insertion line in it.
private struct PhoneDropGap: ViewModifier {
    let id: UUID
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olSelectionScope) private var scope
    @Environment(\.olStyle) private var style

    func body(content: Content) -> some View {
        let target = env.plusDrag.target
        var above = false, below = false, heading = false
        if case let .gap(gapScope, before, after, isHeading) = target, gapScope == scope {
            above = before == id
            below = before == nil && after == id
            heading = isHeading
        }
        return content
            .padding(.top, above ? PhonePlusDrag.gap : 0)
            .padding(.bottom, below ? PhonePlusDrag.gap : 0)
            .overlay(alignment: above ? .top : .bottom) {
                if above || below {
                    OLInsertionLine(heading: heading)
                        .transition(.opacity)
                }
            }
            .animation(style.fading(OLStyle.snappy), value: above)
            .animation(style.fading(OLStyle.snappy), value: below)
    }
}

extension View {
    /// Parts for the dragged + where its task would go (`PhoneMagicPlus`).
    func phoneDropGap(_ id: UUID) -> some View { modifier(PhoneDropGap(id: id)) }
}

extension PhonePlusDrag {
    /// What dragging the + does, as VoiceOver actions on it: "Add to
    /// Inbox", and on a list's page, "New heading" at its end.
    static func spokenActions(on route: PhoneRoute, inboxListID: UUID?) -> [(name: String, request: CaptureRequest)] {
        var actions = [(name: "Add to Inbox", request: CaptureRequest(listID: inboxListID))]
        if case let .list(id) = route {
            var heading = CaptureRequest(listID: id)
            heading.makesHeading = true
            actions.append((name: "New heading", request: heading))
        }
        return actions
    }
}
