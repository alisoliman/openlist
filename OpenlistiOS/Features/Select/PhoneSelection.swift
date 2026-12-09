//
//  PhoneSelection.swift
//  OpenlistiOS
//

import Observation
import SwiftUI

/// A page's selection (`PhoneSelect`): swiping left on a row puts its page
/// in selection with that row picked; a tap picks or drops others, and a
/// finger drawn down the right edge picks every row it passes. The page's
/// bar says how many ("3 selected") with Done, and the select bar takes the
/// dock's place with what can be done to them all. One page selects at a
/// time; going anywhere else ends it.
@Observable
@MainActor
final class PhoneSelection {
    /// The page selecting, by its scope (`olSelectionScope`); nil when none is.
    private(set) var scope: String?
    /// What's picked, in the order it was.
    private(set) var ids: [UUID] = []
    /// Where each row of the pages that select is, on screen, kept as they
    /// move (rows leave as they go): the right edge's drag picks by them.
    @ObservationIgnored private var frames: [UUID: (scope: String, frame: CGRect)] = [:]

    var isActive: Bool { scope != nil }
    var count: Int { ids.count }

    /// Whether `scope`'s page is the one selecting.
    func isSelecting(in scope: String?) -> Bool { scope != nil && self.scope == scope }

    func contains(_ id: UUID) -> Bool { ids.contains(id) }

    /// Puts `scope`'s page in selection, with `id` picked.
    func begin(in scope: String, with id: UUID? = nil) {
        self.scope = scope
        ids = id.map { [$0] } ?? []
    }

    /// Picks `id`, or drops it.
    func toggle(_ id: UUID) {
        if let index = ids.firstIndex(of: id) { ids.remove(at: index) } else { ids.append(id) }
    }

    /// Picks `id` if it isn't; whether it was newly picked.
    @discardableResult
    func pick(_ id: UUID) -> Bool {
        guard !ids.contains(id) else { return false }
        ids.append(id)
        return true
    }

    /// Picks exactly `ids`.
    func set(_ ids: [UUID]) { self.ids = ids }

    /// Leaves selection.
    func end() {
        scope = nil
        ids = []
    }

    /// Drops what's no longer on the page: rows ticked away, moved or trashed.
    func keep(_ shown: Set<UUID>) {
        let kept = ids.filter(shown.contains)
        if kept != ids { ids = kept }
    }

    // MARK: The right edge

    func report(_ id: UUID, in scope: String, frame: CGRect?) {
        frames[id] = frame.map { (scope, $0) }
    }

    /// `scope`'s rows on screen, top to bottom: where the dragged + parts them.
    func rows(in scope: String) -> [(id: UUID, frame: CGRect)] {
        frames.filter { $0.value.scope == scope }.map { (id: $0.key, frame: $0.value.frame) }
            .sorted { $0.frame.minY < $1.frame.minY }
    }

    /// The scope of `route`'s page, where its rows select and part.
    static func scope(for route: PhoneRoute) -> String? {
        switch route {
        case .today, .calendar, .inbox: route.screenIdentifier
        case let .list(id): "\(route.screenIdentifier).\(id)"
        default: nil
        }
    }

    /// The row of the page selecting at `y` on screen, if any.
    func row(at y: CGFloat) -> UUID? {
        guard let scope else { return nil }
        return frames.first { $0.value.scope == scope && $0.value.frame.minY <= y && y < $0.value.frame.maxY }?.key
    }
}

extension EnvironmentValues {
    /// The app's selection, for rows and pages drawn in the Design layer.
    @Entry var phoneSelection: PhoneSelection?
    /// The page whose rows can be selected, as its scope ("screen.today");
    /// nil where rows don't select (Task detail's steps, Find).
    @Entry var olSelectionScope: String?
}

extension View {
    /// Rows on this page can be selected, the page by `scope`.
    func olSelectionScope(_ scope: String) -> some View {
        environment(\.olSelectionScope, scope)
    }
}
