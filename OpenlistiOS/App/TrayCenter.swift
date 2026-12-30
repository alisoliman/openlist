//
//  TrayCenter.swift
//  OpenlistiOS
//

import Foundation
import Observation
import UIKit

/// One message in the tray at the bottom of the screen: "Completed “Pay the
/// ryokan deposit”", "Restored to Home", with Undo while its window lasts.
struct TrayMessage: Identifiable, Equatable {
    /// What happened, including failures that need a warning glyph.
    enum Tone: Equatable {
        case success, danger, warning, accent, neutral
    }

    let id = UUID()
    var text: String
    var icon: String?
    var tone: Tone = .success
    /// How long the message stays, which the Undo ring counts down.
    var seconds: Double
    /// The button's title: "Undo", or an action such as "Open Trash".
    var actionTitle: String?
    /// Whether it stays until dismissed or replaced, with no drain.
    var stays = false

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
    private(set) var countdown: TrayCountdown?
    @ObservationIgnored private var action: (() -> Void)?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var announced: TrayMessage.ID?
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
                                  actionTitle: action == nil ? nil : actionTitle ?? "Undo", stays: messagesStay)
        self.message = message
        self.action = action
        startCountdown(for: message)
        return message
    }

    /// The frontmost tray speaks once. Closing Focus or a sheet returns
    /// the same message to its page without reading it a second time.
    func takeAnnouncement(for id: TrayMessage.ID) -> String? {
        guard let message, message.id == id, announced != id else { return nil }
        announced = id
        let action = message.actionTitle.map { ". \($0) available" } ?? ""
        return message.text + action
    }

    private func startCountdown(for message: TrayMessage) {
        expiry?.cancel()
        guard !message.stays else { return }
        let countdown = TrayCountdown(seconds: message.seconds)
        self.countdown = countdown
        expiry = Task { [weak self] in
            try? await Task.sleep(until: countdown.deadline, clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.dismiss(message.id)
        }
    }

    /// Keep a message within reach during a drag or while the iPad pointer
    /// is over it. Leaving gives it a fresh window, just as on the Mac.
    func hold(_ held: Bool, for id: UUID) {
        guard let message, message.id == id, !message.stays else { return }
        if held {
            expiry?.cancel()
            expiry = nil
            countdown = nil
        } else if countdown == nil {
            startCountdown(for: message)
        }
    }

    /// An outgoing button must never run the next message's action.
    func performAction(for id: UUID? = nil) {
        guard let message, id == nil || message.id == id else { return }
        let action = action
        dismiss(message.id)
        action?()
    }

    /// Takes `id` down, or whatever is on show; a newer message stays.
    func dismiss(_ id: UUID? = nil) {
        guard let message, id == nil || id == message.id else { return }
        self.message = nil
        countdown = nil
        action = nil
        expiry?.cancel()
        expiry = nil
    }

    /// Whether `id` is still the message on show with its action available.
    func isActionAvailable(for id: UUID) -> Bool { message?.id == id && action != nil }
}
