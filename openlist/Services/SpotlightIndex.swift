//
//  SpotlightIndex.swift
//  openlist
//
//  Settings › General › Show tasks in Spotlight and Siri: the open tasks,
//  indexed on this Mac only (Core Spotlight keeps its index on the device),
//  so Spotlight finds them and Siri can suggest them. Turned off, the index
//  is emptied.
//

import AppKit
import CoreSpotlight
import Foundation
import SwiftData
import UniformTypeIdentifiers

/// Where the index goes: Core Spotlight, or a stand-in for checks.
@MainActor
protocol SpotlightIndexing: AnyObject, Sendable {
    /// Empties the domain, then calls `done` once it's gone.
    func deleteDomain(_ domain: String, done: @escaping @Sendable () -> Void)
    func delete(_ ids: [String], done: @escaping @Sendable () -> Void)
    func index(_ entries: [SpotlightIndex.Entry], domain: String, done: @escaping @Sendable () -> Void)
}

@MainActor
final class SpotlightIndex {
    static let domain = "solimanali.openlist.tasks"

    struct Entry: Equatable, Sendable {
        let id: UUID
        let title: String
        let list: String
        let note: String
    }

    private let store: Store
    private let settings: AppSettings
    private let index: any SpotlightIndexing
    private var pending: Task<Void, Never>?
    /// What this launch has indexed. Nil until the first refresh, which
    /// rebuilds the domain: what was indexed before, and done, trashed or
    /// synced away while Openlist was closed, goes.
    private(set) var indexed: [Entry]?
    /// The domain was emptied since the setting went off.
    private var cleared = false
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init(store: Store, settings: AppSettings, index: (any SpotlightIndexing)? = nil) {
        self.store = store
        self.settings = settings
        self.index = index ?? CoreSpotlightIndex()
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Follows saves and the setting from now on, and flushes what's
    /// pending as Openlist quits.
    func start() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshSoon() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        })
        watchSetting()
        refreshSoon(after: 0)
    }

    private func watchSetting() {
        _ = withObservationTracking { settings.indexesTasksInSpotlight } onChange: { [weak self] in
            Task { @MainActor in
                self?.watchSetting()
                self?.refreshSoon(after: 0)
            }
        }
    }

    private func refreshSoon(after delay: Double = 2) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    /// The refresh a save asked for, done now, waiting a moment for the
    /// index to take it, as Openlist quits.
    func flush() {
        guard pending != nil else { return }
        pending?.cancel()
        pending = nil
        let done = DispatchSemaphore(value: 0)
        refresh { done.signal() }
        _ = done.wait(timeout: .now() + 0.5)
    }

    /// The open tasks Spotlight lists, with their list and the start of
    /// their note: none in Trash, done, in an archived list, or in a
    /// meeting's notes still waiting in the Inbox (`lists` has only the
    /// lists to index).
    static func entries(_ tasks: [Block], lists: [UUID: String]) -> [Entry] {
        tasks.compactMap { task -> Entry? in
            guard task.isTask, !task.isCompleted, task.trashID == nil, !task.displayTitle.isEmpty,
                  let listID = task.listID, let list = lists[listID] else { return nil }
            return Entry(id: task.id, title: task.displayTitle, list: list, note: String(task.note.prefix(300)))
        }
        .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// Brings the index up to the library: the first time a launch, the
    /// whole domain; after that, what changed.
    func refresh(done: @escaping @Sendable () -> Void = {}) {
        guard settings.indexesTasksInSpotlight else {
            guard !cleared else { return done() }
            cleared = true
            indexed = []
            index.deleteDomain(Self.domain, done: done)
            return
        }
        cleared = false
        let kind = BlockKind.task.rawValue
        let tasks = (try? store.context.fetch(FetchDescriptor<Block>(predicate: #Predicate {
            $0.kindRaw == kind && $0.trashID == nil && !$0.isCompleted
        }))) ?? []
        let lists = Dictionary(store.allLists().map { ($0.id, $0.displayTitle) }, uniquingKeysWith: { first, _ in first })
        let entries = Self.entries(tasks, lists: lists)
        guard let indexed else {
            // The first refresh of a launch rebuilds the domain.
            self.indexed = entries
            let index = self.index
            index.deleteDomain(Self.domain) {
                Task { @MainActor in index.index(entries, domain: Self.domain, done: done) }
            }
            return
        }
        guard entries != indexed else { return done() }
        let gone = Set(indexed.map(\.id)).subtracting(entries.map(\.id)).map(\.uuidString)
        let changed = entries.filter { !indexed.contains($0) }
        self.indexed = entries
        if !gone.isEmpty { index.delete(gone) {} }
        if changed.isEmpty { done() } else { index.index(changed, domain: Self.domain, done: done) }
    }
}

/// Core Spotlight's own index for Openlist, on this Mac.
@MainActor
private final class CoreSpotlightIndex: SpotlightIndexing {
    private let index = CSSearchableIndex(name: "Openlist")

    func deleteDomain(_ domain: String, done: @escaping @Sendable () -> Void) {
        index.deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in done() }
    }

    func delete(_ ids: [String], done: @escaping @Sendable () -> Void) {
        index.deleteSearchableItems(withIdentifiers: ids) { _ in done() }
    }

    func index(_ entries: [SpotlightIndex.Entry], domain: String, done: @escaping @Sendable () -> Void) {
        let items = entries.map { entry -> CSSearchableItem in
            let attributes = CSSearchableItemAttributeSet(contentType: .text)
            attributes.title = entry.title
            attributes.contentDescription = [entry.list, entry.note].filter { !$0.isEmpty }.joined(separator: " · ")
            attributes.keywords = ["task", "openlist", entry.list].filter { !$0.isEmpty }
            return CSSearchableItem(uniqueIdentifier: entry.id.uuidString, domainIdentifier: domain, attributeSet: attributes)
        }
        guard !items.isEmpty else { return done() }
        index.indexSearchableItems(items) { _ in done() }
    }
}
