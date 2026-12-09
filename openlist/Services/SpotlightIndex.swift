//
//  SpotlightIndex.swift
//  openlist
//
//  Settings › General › Show tasks in Spotlight and Siri: the open tasks,
//  indexed on this Mac only (Core Spotlight keeps its index on the device),
//  so Spotlight finds them and Siri can suggest them. Turned off, the index
//  is emptied. The iPhone's Settings › Spotlight and Siri indexes the same
//  way, on the iPhone.
//

#if os(macOS)
import AppKit
#endif
import CoreSpotlight
import Foundation
import SwiftData
import UniformTypeIdentifiers

/// A task as Spotlight lists it.
nonisolated struct SpotlightEntry: Equatable, Sendable {
    let id: UUID
    let title: String
    let list: String
    let note: String
}

/// Where the index goes: Core Spotlight, or a stand-in for checks. Called
/// from the index's own queue; `done` may come back on any thread.
nonisolated protocol SpotlightIndexing: Sendable {
    func deleteDomain(_ domain: String, done: @escaping @Sendable () -> Void)
    func delete(_ ids: [String], done: @escaping @Sendable () -> Void)
    func index(_ entries: [SpotlightEntry], domain: String, done: @escaping @Sendable () -> Void)
}

@MainActor
final class SpotlightIndex {
    nonisolated static let domain = "solimanali.openlist.tasks"
    typealias Entry = SpotlightEntry

    private let store: Store
    private let settings: AppSettings
    private let worker: SpotlightWorker
    private var pending: Task<Void, Never>?
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init(store: Store, settings: AppSettings, index: (any SpotlightIndexing)? = nil) {
        self.store = store
        self.settings = settings
        worker = SpotlightWorker(index: index ?? CoreSpotlightIndex())
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Whether a refresh is waiting out its pause.
    var isPending: Bool { pending != nil }

    /// Follows saves and the setting from now on, and flushes what's
    /// pending as Openlist quits (on the iPhone, its environment calls
    /// `flushed()` as the app goes to the background).
    func start() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshSoon() }
        })
        #if os(macOS)
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.flush() }
        })
        #endif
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

    /// A refresh once saves pause.
    func refreshSoon(after delay: Double = 2) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            pending = nil
            refresh()
        }
    }

    /// As Openlist quits: the refresh a save asked for, done now, and
    /// everything sent to the index waited for, a second at most. Returns
    /// whether it all landed in time.
    @discardableResult
    func flush(timeout: Double = 1) -> Bool {
        if pending != nil {
            pending?.cancel()
            pending = nil
            refresh()
        }
        return worker.drain(timeout: timeout)
    }

    /// A refresh now, whether or not a save has asked for one yet, then
    /// everything sent to the index waited for, without holding up the main
    /// actor: what the iPhone does with the background time it's given as it
    /// leaves the screen, once its last save has landed.
    func flushed() async {
        pending?.cancel()
        pending = nil
        refresh()
        await withCheckedContinuation { landed in worker.whenDrained { landed.resume() } }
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

    /// Sends the library as it is now to the index's queue, which brings
    /// the index up to it: the first time a launch by rebuilding the
    /// domain, after that only what changed; a refresh overtaken by a newer
    /// one before its turn is skipped.
    func refresh(done: @escaping @Sendable () -> Void = {}) {
        guard settings.indexesTasksInSpotlight else { return worker.apply(nil, done: done) }
        let kind = BlockKind.task.rawValue
        let tasks = (try? store.context.fetch(FetchDescriptor<Block>(predicate: #Predicate {
            $0.kindRaw == kind && $0.trashID == nil && !$0.isCompleted
        }))) ?? []
        let lists = Dictionary(store.allLists().map { ($0.id, $0.displayTitle) }, uniquingKeysWith: { first, _ in first })
        worker.apply(Self.entries(tasks, lists: lists), done: done)
    }
}

/// The index's own serial queue: each refresh's deletions and additions in
/// turn, each waited for before the next, so a later refresh never lands
/// under an earlier one. Only the newest refresh queued is applied.
nonisolated final class SpotlightWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "solimanali.openlist.spotlight")
    private let index: any SpotlightIndexing
    private let lock = NSLock()
    /// The newest refresh sent, which a queued older one gives way to.
    private var generation = 0
    // Read and written on `queue` only.
    /// What's in the index this launch; nil until the domain is rebuilt.
    private var applied: [UUID: SpotlightEntry]?
    /// The domain was emptied since the setting went off.
    private var cleared = false

    init(index: any SpotlightIndexing) {
        self.index = index
    }

    /// Brings the index to `desired`, or empties it for nil.
    func apply(_ desired: [SpotlightEntry]?, done: @escaping @Sendable () -> Void) {
        lock.lock()
        generation += 1
        let mine = generation
        lock.unlock()
        queue.async { [self] in
            defer { done() }
            lock.lock()
            let newest = generation
            lock.unlock()
            guard mine == newest else { return }
            guard let desired else {
                guard !cleared else { return }
                cleared = true
                applied = [:]
                wait { index.deleteDomain(SpotlightIndex.domain, done: $0) }
                return
            }
            cleared = false
            if applied == nil {
                wait { index.deleteDomain(SpotlightIndex.domain, done: $0) }
                applied = [:]
            }
            let current = applied ?? [:]
            let wanted = Dictionary(desired.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let gone = current.keys.filter { wanted[$0] == nil }.map(\.uuidString)
            let changed = desired.filter { current[$0.id] != $0 }
            if !gone.isEmpty { wait { index.delete(gone, done: $0) } }
            if !changed.isEmpty { wait { index.index(changed, domain: SpotlightIndex.domain, done: $0) } }
            applied = wanted
        }
    }

    /// Calls `done` once everything sent so far has landed, on the queue.
    func whenDrained(_ done: @escaping @Sendable () -> Void) {
        queue.async(execute: done)
    }

    /// Waits for everything sent so far, up to `timeout` seconds.
    func drain(timeout: Double) -> Bool {
        let drained = DispatchSemaphore(value: 0)
        queue.async { drained.signal() }
        return drained.wait(timeout: .now() + timeout) == .success
    }

    /// Runs one call to the index and waits for it, a few seconds at most.
    private func wait(_ call: (@escaping @Sendable () -> Void) -> Void) {
        let landed = DispatchSemaphore(value: 0)
        call { landed.signal() }
        _ = landed.wait(timeout: .now() + 5)
    }
}

/// Core Spotlight's own index for Openlist, on this device.
nonisolated private final class CoreSpotlightIndex: SpotlightIndexing, @unchecked Sendable {
    private let index = CSSearchableIndex(name: "Openlist")

    func deleteDomain(_ domain: String, done: @escaping @Sendable () -> Void) {
        index.deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in done() }
    }

    func delete(_ ids: [String], done: @escaping @Sendable () -> Void) {
        index.deleteSearchableItems(withIdentifiers: ids) { _ in done() }
    }

    func index(_ entries: [SpotlightEntry], domain: String, done: @escaping @Sendable () -> Void) {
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
