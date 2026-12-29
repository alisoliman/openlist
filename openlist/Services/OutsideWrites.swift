//
//  OutsideWrites.swift
//  openlist
//

import Foundation
import SwiftData

/// Tells the Store's own saves from what anything else wrote to the library:
/// another device through iCloud, a second copy of the app, or a context
/// here apart from the Store's.
///
/// Core Data announces every save as a remote change, the Store's own and
/// CloudKit's notes on an upload included, and a refresh after those finds
/// nothing new. The library's history says who wrote what, so the Store's
/// context signs its saves, and whatever isn't signed so counts as news.
@MainActor
final class OutsideWrites {
    /// How many saves a look reads. A longer run counts as news, unread.
    nonisolated static let limit = 50
    /// Who CloudKit's notes on its transfers are from. They change nothing in
    /// the library; its imports, setups and resets can, so those count.
    private static let notes: Set<String> = ["NSCloudKitMirroringDelegate.export", "NSCloudKitMirroringDelegate.event"]

    /// The Store's signature this launch. Two copies of the app open at once
    /// never share a process number.
    private let author = "openlist.\(ProcessInfo.processInfo.processIdentifier)"
    private let container: ModelContainer
    /// How long after a save it is announced and read, in seconds.
    private let pause: TimeInterval
    /// Where the last look ended.
    private var token: DefaultHistoryToken?

    /// `context` is the Store's.
    init(apartFrom context: ModelContext, pause: TimeInterval = ICloudSyncMonitor.pause) {
        self.pause = pause
        container = context.container
        context.author = author
    }

    /// Whether anything else has written since this was last asked. Yes too
    /// when the history can't say: the first time, once it has been pruned
    /// past the last look, and when it can't be read.
    func arrived(now: Date = .now) -> Bool {
        let reader = ModelContext(container)
        reader.autosaveEnabled = false
        if let last = token {
            var since = HistoryDescriptor<DefaultHistoryTransaction>(predicate: #Predicate { $0.token > last },
                                                                    sortBy: [SortDescriptor(\.transactionIdentifier)])
            since.fetchLimit = UInt64(Self.limit)
            if let writes = try? reader.fetchHistory(since), writes.count < Self.limit,
               writes.allSatisfy({ $0.author == author || Self.notes.contains($0.author ?? "") }) {
                token = writes.last?.token ?? last
                return false
            }
        }
        // The refresh this asks for reads all there is, so the next look
        // starts after the newest save. But one newer than the pause is still
        // to be announced, and the Store's context may not have it yet: it's
        // left for the look that follows.
        var newest = HistoryDescriptor<DefaultHistoryTransaction>(sortBy: [SortDescriptor(\.transactionIdentifier, order: .reverse)])
        newest.fetchLimit = 1
        if let save = (try? reader.fetchHistory(newest))?.first, now.timeIntervalSince(save.timestamp) >= pause {
            token = save.token
        }
        return true
    }
}

extension Store {
    /// Whether a refresh has something to do with no outside write: a save or
    /// a file for iCloud that failed and is tried again, or a library an
    /// iCloud account change has emptied, Inbox and all.
    var awaitsRefresh: Bool { persistenceError != nil || syncPreparationError != nil || inboxList() == nil }
}
