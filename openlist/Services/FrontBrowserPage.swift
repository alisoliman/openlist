//
//  FrontBrowserPage.swift
//  openlist
//
//  The page open in the browser in front, which Mac quick capture attaches
//  to the task ("From Safari", MacCapture): its title and address, asked of
//  the browser over Apple Events, which macOS asks the person to allow
//  once per browser. Nothing is read from a browser that isn't in front.
//

import AppKit
import Foundation

nonisolated struct BrowserPage: Equatable, Sendable {
    /// What the browser calls itself: "Safari", "Chrome".
    var appName: String
    var title: String?
    var url: URL?

    var source: TaskSource { .browser(title: title, url: url, appName: appName) }
}

@MainActor
enum FrontBrowser {
    /// The browsers whose front page can be read, by bundle identifier: each
    /// one's name and the script that returns its front tab's title and URL.
    nonisolated static let browsers: [String: (name: String, script: String)] = {
        let safari = "tell front document to return {name, URL}"
        let chromium = "tell active tab of front window to return {title, URL}"
        return [
            "com.apple.Safari": ("Safari", safari),
            "com.apple.SafariTechnologyPreview": ("Safari", safari),
            "com.google.Chrome": ("Chrome", chromium),
            "com.brave.Browser": ("Brave", chromium),
            "com.microsoft.edgemac": ("Edge", chromium),
            "company.thebrowser.Browser": ("Arc", chromium),
            "com.vivaldi.Vivaldi": ("Vivaldi", chromium),
        ]
    }()

    /// Whether `app` is a browser whose page quick capture can attach.
    static func isBrowser(_ app: NSRunningApplication?) -> Bool {
        if reviewPage != nil { return true }
        guard let id = app?.bundleIdentifier else { return false }
        return browsers[id] != nil
    }

    /// The front page of `app`, or nil when it isn't a browser, has no page
    /// open, or the person hasn't allowed Openlist to ask it.
    static func page(of app: NSRunningApplication?) async -> BrowserPage? {
        if let reviewPage { return reviewPage }
        guard let id = app?.bundleIdentifier, let browser = browsers[id] else { return nil }
        return await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: read(bundleID: id, name: browser.name, script: browser.script))
            }
        }
    }

    /// Scripts run one at a time, off the main thread: the first one to a
    /// browser waits for the person to allow it.
    private nonisolated static let queue = DispatchQueue(label: "solimanali.openlist.front-browser")

    private nonisolated static func read(bundleID: String, name: String, script: String) -> BrowserPage? {
        let source = "tell application id \"\(bundleID)\"\n\(script)\nend tell"
        guard let apple = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        let result = apple.executeAndReturnError(&error)
        guard error == nil, result.numberOfItems >= 2 else { return nil }
        let title = result.atIndex(1)?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only a web page's address; a browser's own pages keep their title.
        let url = result.atIndex(2)?.stringValue.flatMap(URL.init(string:))
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
        guard title?.isEmpty == false || url != nil else { return nil }
        return BrowserPage(appName: name, title: title?.isEmpty == true ? nil : title, url: url)
    }

    /// A review session's page, from `OpenlistReviewBrowserPage`
    /// ("Safari|Title|https://…"), so the attachment can be photographed
    /// without a browser or the Automation prompt.
    static let reviewPage: BrowserPage? = {
        #if DEBUG
        guard ReviewSession.identifier != nil,
              let value = ProcessInfo.processInfo.environment["OpenlistReviewBrowserPage"] else { return nil }
        let parts = value.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count >= 2 else { return nil }
        return BrowserPage(appName: parts[0], title: parts[1], url: parts.count > 2 ? URL(string: parts[2]) : nil)
        #else
        return nil
        #endif
    }()
}
