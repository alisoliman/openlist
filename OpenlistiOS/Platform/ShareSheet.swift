//
//  ShareSheet.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

/// What a page shares, made when its share button is tapped rather than on
/// every redraw: a list's Markdown, say.
struct ShareItem: Identifiable {
    let id = UUID()
    let text: String
}

/// The system share sheet for `item`'s text.
struct ShareSheet: UIViewControllerRepresentable {
    let item: ShareItem

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [item.text], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
