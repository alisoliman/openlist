//
//  SharedCaptures.swift
//  Shared between the iPhone app and its share extension.
//

import Foundation

/// What the Share sheet's Add to Openlist hands the app: the words, the
/// page they came from, and where the task goes.
nonisolated struct SharedCapture: Codable, Equatable, Identifiable, Sendable {
    /// The day the share sheet's chip picks, counted from when it was
    /// shared.
    enum Day: String, Codable, CaseIterable, Sendable {
        case today, tonight, tomorrow, nextWeek, someday

        var title: String {
            switch self {
            case .today: "Today"
            case .tonight: "Tonight"
            case .tomorrow: "Tomorrow"
            case .nextWeek: "Next week"
            case .someday: "Someday"
            }
        }

        var symbol: String {
            switch self {
            case .today: "sun.max"
            case .tonight: "moon"
            case .tomorrow: "sunrise"
            case .nextWeek: "calendar"
            case .someday: "archivebox"
            }
        }
    }

    var id = UUID()
    var text: String
    /// A note to go with it: an older version's link.
    var note = ""
    var sharedAt = Date.now
    /// The page shared, and its title, which the task keeps as its source.
    /// Absent from shares queued by an older version.
    var url: URL?
    var pageTitle: String?
    /// The list chosen, nil for the Inbox (or an `@list` in the words).
    var listID: UUID?
    /// The day chosen; nil from an older version, which left it to the words.
    var day: Day?

    /// The task a share makes (`PhoneShare`): a page as "Read: <its
    /// title>" when only its title came with it; otherwise the words shared.
    static func title(words: String, pageTitle: String?, hasLink: Bool) -> String {
        guard hasLink, let pageTitle, !pageTitle.isEmpty, words.isEmpty || words == pageTitle else { return words }
        return "Read: \(pageTitle)"
    }
}

/// The shares waiting in the App Group for the app to file. The extension
/// can't reach the library, which is the app's alone, so it only appends;
/// the app reads what's waiting, files each one, and takes each out of the
/// file only once its task is saved, so a crash or the system ending the
/// app midway loses nothing. Each step is coordinated with the other process.
nonisolated enum SharedCaptures {
    static let fileName = "shared-captures.json"

    /// Why a share can't be left for the app: a build without the App Group,
    /// as an unsigned one is, has nowhere both can reach.
    struct Unavailable: LocalizedError {
        var errorDescription: String? { "This build of Openlist can’t take shares. Open Openlist and add it there." }
    }

    /// The file in `container`, the App Group's unless a test says otherwise.
    static func url(in container: URL? = AppGroup.containerURL) -> URL? {
        container?.appendingPathComponent(fileName)
    }

    /// Adds shares to the file, after those already waiting.
    static func append(_ captures: [SharedCapture], container: URL? = AppGroup.containerURL) throws {
        guard let url = url(in: container) else { throw Unavailable() }
        var failure: Error?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { url in
            do {
                let waiting = read(url)
                try JSONEncoder().encode(waiting + captures).write(to: url, options: .atomic)
            } catch {
                failure = error
            }
        }
        if let error = coordinationError ?? failure { throw error }
    }

    /// Every share waiting, oldest first, left in the file until `remove`
    /// takes it out.
    static func pending(container: URL? = AppGroup.containerURL) -> [SharedCapture] {
        guard let url = url(in: container), FileManager.default.fileExists(atPath: url.path) else { return [] }
        var waiting: [SharedCapture] = []
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            waiting = read(url)
        }
        return waiting
    }

    /// Takes the shares `ids` names out of the file, filed, leaving any the
    /// extension added meanwhile; the file goes once nothing's left in it.
    static func remove(_ ids: Set<UUID>, container: URL? = AppGroup.containerURL) throws {
        guard !ids.isEmpty, let url = url(in: container), FileManager.default.fileExists(atPath: url.path) else { return }
        var failure: Error?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { url in
            do {
                let left = read(url).filter { !ids.contains($0.id) }
                if left.isEmpty {
                    try FileManager.default.removeItem(at: url)
                } else {
                    try JSONEncoder().encode(left).write(to: url, options: .atomic)
                }
            } catch {
                failure = error
            }
        }
        if let error = coordinationError ?? failure { throw error }
    }

    private static func read(_ url: URL) -> [SharedCapture] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([SharedCapture].self, from: data)) ?? []
    }
}
