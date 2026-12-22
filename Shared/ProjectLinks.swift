//
//  ProjectLinks.swift
//  Openlist
//

import Foundation

/// Openlist's pages on GitHub, which the Mac's Help menu and the iPhone's
/// Settings open in the browser. Forks change `repository`.
nonisolated enum ProjectLinks {
    static let repository = URL(string: "https://github.com/alisoliman/openlist")!
    static let guides = repository.appending(path: "blob/main/docs/README.md")
    static let support = repository.appending(path: "blob/main/docs/SUPPORT.md")
    static let privacy = repository.appending(path: "blob/main/docs/PRIVACY.md")
    static let releases = repository.appending(path: "releases/latest")
    static let newIssue = repository.appending(path: "issues/new/choose")
}
