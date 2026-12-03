//
//  TrayCenter.swift
//  OpenlistiOS
//

import Foundation
import Observation
import SwiftUI
import UIKit

/// One message in the tray at the bottom of the screen: "Completed “Pay the
/// ryokan deposit”", "Restored to Home", with Undo while its window lasts.
struct TrayMessage: Identifiable, Equatable {
    /// The colour of the bar that drains under the message, by what happened.
    enum Tone: Equatable {
        case success, danger, warning, accent, neutral
    }

    let id = UUID()
    var text: String
    var icon: String?
    var tone: Tone = .success
    /// How long the message stays, which the drain bar counts down.
    var seconds: Double
    /// The button's title: "Undo", or an action such as "Open Trash".
    var actionTitle: String?
    /// When it appeared, so a view drawn later drains from the right place.
    var shownAt: Date = .now
    /// Whether it stays until dismissed or replaced, with no drain.
    var stays = false
    /// The column it stands under, in the window, when the page on show is
    /// split into columns and acts in one (`trayColumn()`); nil, it spans
    /// the page.
    var column: CGRect?

    static func == (lhs: TrayMessage, rhs: TrayMessage) -> Bool { lhs.id == rhs.id }

    /// The words either side of the task the message names, so a tray short
    /// of room can cut the name alone to a line: "Completed", "Close out Q2
    /// retro actions", "" for "Completed “Close out Q2 retro actions”". Nil
    /// when it names none.
    var quoted: (lead: String, name: String, tail: String)? {
        guard let open = text.range(of: "“"), let close = text.range(of: "”", options: .backwards),
              open.upperBound <= close.lowerBound else { return nil }
        let name = text[open.upperBound..<close.lowerBound]
        guard !name.isEmpty else { return nil }
        let trim = { (part: Substring) in part.trimmingCharacters(in: .whitespaces) }
        return (trim(text[..<open.lowerBound]), String(name), trim(text[close.upperBound...]))
    }
}

/// The app's one tray. A new message replaces the one on show, in place, and
/// its drain starts over, as the Mac's tray does. VoiceOver announces each.
@Observable
@MainActor
final class TrayCenter {
    private(set) var message: TrayMessage?
    /// The column the tray stands under while it's on screen, and who set it.
    @ObservationIgnored private var column: (owner: UUID, frame: CGRect)?
    @ObservationIgnored private var action: (() -> Void)?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    /// Whether messages stay until dismissed or replaced, rather than for
    /// their seconds. UI tests ask for it, as a loaded simulator can take
    /// longer than a message's seconds to reach its Undo.
    let messagesStay: Bool

    init(messagesStay: Bool = TrayCenter.launchAsksMessagesToStay) {
        self.messagesStay = messagesStay
    }

    /// `OpenlistTraysStay=1` in a Debug review session's launch environment.
    nonisolated static var launchAsksMessagesToStay: Bool {
        #if DEBUG
        ReviewSession.identifier != nil && ProcessInfo.processInfo.environment["OpenlistTraysStay"] == "1"
        #else
        false
        #endif
    }

    /// Shows `text` for `seconds`. `action` runs if the button is tapped while
    /// it's on show (`actionTitle` defaults to "Undo" when there is one).
    @discardableResult
    func show(_ text: String, icon: String? = nil, tone: TrayMessage.Tone = .success, seconds: Double = 5,
              actionTitle: String? = nil, action: (() -> Void)? = nil) -> TrayMessage {
        // With VoiceOver or Switch Control, reaching the button takes longer
        // than a glance (Accessibility › Cognitive: "Minimize use of
        // time-boxed interface elements").
        let reachesSlowly = UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
        let seconds = action != nil && reachesSlowly ? max(seconds, 20) : seconds
        let message = TrayMessage(text: text, icon: icon, tone: tone, seconds: seconds,
                                  actionTitle: action == nil ? nil : actionTitle ?? "Undo", stays: messagesStay,
                                  column: column?.frame)
        self.message = message
        self.action = action
        expiry?.cancel()
        expiry = nil
        guard !messagesStay else { return message }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.dismiss(message.id)
        }
        return message
    }

    /// The button: runs the action once and takes the message down.
    func performAction() {
        let action = action
        dismiss(message?.id)
        action?()
    }

    /// Takes `id` down, or whatever is on show; a newer message stays.
    func dismiss(_ id: UUID? = nil) {
        guard let message, id == nil || id == message.id else { return }
        self.message = nil
        action = nil
        expiry?.cancel()
        expiry = nil
    }

    /// Whether `id` is still the message on show with its action available.
    func isActionAvailable(for id: UUID) -> Bool { message?.id == id && action != nil }

    /// Stands the tray under `frame`, in the window, for `owner`'s column;
    /// nil gives it back the page, if `owner` still has it. The message on
    /// show moves with it.
    func setColumn(_ frame: CGRect?, for owner: UUID) {
        if let frame {
            column = (owner, frame)
        } else if column?.owner == owner {
            column = nil
        } else {
            return
        }
        if message != nil, message?.column != column?.frame { message?.column = column?.frame }
    }
}

extension View {
    /// Stands the tray under this view while it's on screen, rather than
    /// across the page: a column of a page split into columns, which the
    /// tray's messages are about (an iPad's Today, beside its hours).
    func trayColumn(_ isOn: Bool) -> some View {
        modifier(TrayColumn(isOn: isOn))
    }
}

private struct TrayColumn: ViewModifier {
    let isOn: Bool
    @Environment(PhoneEnvironment.self) private var env
    @State private var owner = UUID()
    @State private var frame: CGRect?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                self.frame = frame
                if isOn { env.tray.setColumn(frame, for: owner) }
            }
            .onChange(of: isOn) { _, isOn in env.tray.setColumn(isOn ? frame : nil, for: owner) }
            .onAppear { if isOn, let frame { env.tray.setColumn(frame, for: owner) } }
            .onDisappear { env.tray.setColumn(nil, for: owner) }
    }
}
