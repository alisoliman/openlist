//
//  SpotlightIndex.swift
//  openlist
//
//  Settings › General › Show tasks in Spotlight and Siri: the open tasks,
//  indexed on this Mac only (Core Spotlight keeps its index on the device),
//  so Spotlight finds them and Siri can suggest them. Turned off, the index
//  is emptied.
//

import CoreSpotlight
import Foundation
import SwiftData
import UniformTypeIdentifiers

@MainActor
final class SpotlightIndex {
    static let domain = "solimanali.openlist.tasks"
    private let store: Store
    private let settings: AppSettings
    private let index: CSSearchableIndex
    private var pending: Task<Void, Never>?
    /// What was last indexed, so a save that changes no open task indexes nothing.
    private var indexed: [SpotlightIndex.Entry] = []
    private var observer: NSObjectProtocol?
    /// The index was emptied since the setting went off.
    private var cleared = false

    struct Entry: Equatable {
        let id: UUID
        let title: String
        let list: String
        let note: String
    }

    init(store: Store, settings: AppSettings, index: CSSearchableIndex = CSSearchableIndex(name: "Openlist")) {
        self.store = store
        self.settings = settings
        self.index = index
    }

    /// Follows saves and the setting from now on.
    func start() {
        observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshSoon() }
        }
        watchSetting()
        refreshSoon()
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

    /// The open tasks as Spotlight lists them: title, list and the start of the note.
    static func entries(_ tasks: [Block], lists: [UUID: String]) -> [Entry] {
        tasks.filter { $0.isTask && !$0.isCompleted && $0.trashID == nil && !$0.displayTitle.isEmpty }
            .map { Entry(id: $0.id, title: $0.displayTitle, list: $0.listID.flatMap { lists[$0] } ?? "", note: String($0.note.prefix(300))) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    func refresh() {
        guard settings.indexesTasksInSpotlight else {
            guard !cleared else { return }
            cleared = true
            indexed = []
            index.deleteSearchableItems(withDomainIdentifiers: [Self.domain]) { _ in }
            return
        }
        cleared = false
        let kind = BlockKind.task.rawValue
        let tasks = (try? store.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.kindRaw == kind && $0.trashID == nil }))) ?? []
        let lists = Dictionary(store.allLists(includeArchived: false).map { ($0.id, $0.displayTitle) }, uniquingKeysWith: { first, _ in first })
        let entries = Self.entries(tasks, lists: lists)
        guard entries != indexed else { return }
        let gone = Set(indexed.map(\.id)).subtracting(entries.map(\.id)).map(\.uuidString)
        indexed = entries
        if !gone.isEmpty { index.deleteSearchableItems(withIdentifiers: gone) { _ in } }
        let items = entries.map { entry -> CSSearchableItem in
            let attributes = CSSearchableItemAttributeSet(contentType: .text)
            attributes.title = entry.title
            attributes.contentDescription = [entry.list, entry.note].filter { !$0.isEmpty }.joined(separator: " · ")
            attributes.keywords = ["task", "openlist"] + (entry.list.isEmpty ? [] : [entry.list])
            return CSSearchableItem(uniqueIdentifier: entry.id.uuidString, domainIdentifier: Self.domain, attributeSet: attributes)
        }
        index.indexSearchableItems(items) { _ in }
    }
}
