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
    private var returnID: UUID?
    var isReturning: Bool { returnID != nil }
    /// Where the + rests, and where "Drop for Inbox" is, in the window.
    @ObservationIgnored var home: CGRect = .zero
    @ObservationIgnored var inboxZone: CGRect = .zero
    /// Hit-test against the rows before they part. The reported frames
    /// include any half-open gap and change as the finger passes a row.
    @ObservationIgnored private var baseline: (scope: String, rows: [(id: UUID, frame: CGRect)])?

    var isDragging: Bool { location != nil }

    /// How tall the gap the rows part to is.
    nonisolated static let gap: CGFloat = 52
    /// How near a list page's left edge a drop makes a heading.
    nonisolated static let headingEdge: CGFloat = 44
    /// Over an empty page, below its bar and title.
    nonisolated static let emptyPageTop: CGFloat = 160

    func lift() {
        baseline = nil
        returnID = nil
        location = nil
        isLifted = true
    }

    /// The + at `point`, over the page whose rows are `rows` (top to
    /// bottom, in the window) as `scope`; `headings` when it's a list's page.
    func move(to point: CGPoint, scope: String?, rows live: [(id: UUID, frame: CGRect)], headings: Bool) {
        location = point
        if !inboxZone.isEmpty, inboxZone.insetBy(dx: -8, dy: -8).contains(point) {
            target = .inbox
            return
        }
        // The list can scroll behind the dock. Returning the + to its
        // own spot must cancel, even with a row directly underneath.
        guard let scope, home.isEmpty || point.y < home.minY else {
            target = nil
            return
        }
        let rows: [(id: UUID, frame: CGRect)]
        if let baseline, baseline.scope == scope,
           baseline.rows.elementsEqual(live, by: { $0.id == $1.id && $0.frame.size == $1.frame.size }) {
            rows = baseline.rows
        } else {
            // A row could have left the page while + was held.
            rows = live
            baseline = (scope, live)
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
        let index = rows.firstIndex { $0.frame.midY > point.y } ?? rows.count
        let heading = headings && point.x < Self.headingEdge
        target = .gap(scope: scope, before: index < rows.count ? rows[index].id : nil,
                      after: index > 0 ? rows[index - 1].id : nil, heading: heading)
    }

    /// Let go: where it adds, if anywhere; the + goes home either way.
    func drop(animated: Bool = true) -> Target? {
        let target = self.target
        settle(animated: animated && target == nil)
        return target
    }

    /// Back home: springing there from where it was let go, or at once.
    func settle(animated: Bool = true) {
        baseline = nil
        inboxZone = .zero
        target = nil
        isLifted = false
        guard animated, location != nil, !home.isEmpty else {
            returnID = nil
            location = nil
            return
        }
        let id = UUID()
        withAnimation(OLStyle.bouncy, completionCriteria: .logicallyComplete) {
            returnID = id
            location = CGPoint(x: home.midX, y: home.midY)
        } completion: { [weak self] in
            // A second drag can already be on its own way home.
            guard let self, self.returnID == id else { return }
            self.returnID = nil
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
        var edge: VerticalEdge?
        var heading = false
        if case let .gap(gapScope, before, after, isHeading) = target, gapScope == scope {
            if before == id { edge = .top }
            if before == nil && after == id { edge = .bottom }
            heading = edge != nil && isHeading
        }
        return content
            .modifier(PartingRow(edge: edge, heading: heading))
            .animation(style.animation(.easeOut(duration: 0.16)), value: edge)
    }
}

/// Give the stack the actual space occupied on each frame. Animating
/// padding on just one row would move its neighbours to their final
/// positions immediately, drawing titles over each other on a fast drag.
private struct PartingRow: ViewModifier, Animatable {
    let edge: VerticalEdge?
    let heading: Bool
    var animatableData: AnimatablePair<CGFloat, CGFloat>

    init(edge: VerticalEdge?, heading: Bool) {
        self.edge = edge
        self.heading = heading
        animatableData = AnimatablePair(edge == .top ? PhonePlusDrag.gap : 0,
                                       edge == .bottom ? PhonePlusDrag.gap : 0)
    }

    func body(content: Content) -> some View {
        let top = max(0, animatableData.first)
        let bottom = max(0, animatableData.second)
        content
            .padding(.top, top)
            .padding(.bottom, bottom)
            .overlay(alignment: edge == .top ? .top : .bottom) {
                if let edge {
                    let room = edge == .top ? top : bottom
                    OLInsertionLine(heading: heading)
                        .frame(height: room)
                        .clipped()
                        .opacity(min(1, room / 32))
                        .transition(.identity)
                }
            }
    }
}

extension View {
    /// Parts for the dragged + where its task would go (`PhoneMagicPlus`).
    func phoneDropGap(_ id: UUID) -> some View { modifier(PhoneDropGap(id: id)) }
}

extension PhonePlusDrag {
    /// Only list pages take headings. Other task pages take a new row,
    /// and on a page without rows the dock offers just the Inbox.
    static func hint(on route: PhoneRoute) -> String? {
        guard PhoneSelection.scope(for: route) != nil else { return nil }
        if case .list = route { return "Left edge for a heading" }
        return "Drop between tasks"
    }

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
