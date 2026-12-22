//
//  FnHoldMonitor.swift
//  openlist
//

import AppKit
import CoreGraphics
import Observation

/// Hold fn (🌐) to talk, as a press is read: held for `threshold` with
/// nothing else pressed, it starts listening, and letting go stops. A
/// quick tap, or fn with another key (fn-arrow, fn-F5, ⌃fn), never starts
/// anything, so they still do what macOS does with them.
struct FnHoldGesture: Equatable {
    enum Event: Equatable {
        /// fn went down; `withModifiers` when ⌘, ⌥, ⌃ or ⇧ was already held.
        case fnDown(withModifiers: Bool)
        case fnUp
        /// Another key, or another modifier, while fn is down.
        case otherKey
        /// The hold's timer, armed by `arm` with its number.
        case held(Int)
    }

    enum Action: Equatable {
        case none
        /// Fire `.held(number)` after `threshold`.
        case arm(Int)
        case start
        case stop
    }

    /// About as long as a tap can last; a hold is longer.
    static let threshold: TimeInterval = 0.3

    private enum State: Equatable {
        case idle
        case pressed(Int)
        case holding
        /// fn is down but part of a shortcut, until it's let go.
        case interrupted
    }

    private var state = State.idle
    private var presses = 0

    /// Listening, until fn is let go.
    var isHolding: Bool { state == .holding }

    mutating func handle(_ event: Event) -> Action {
        switch (state, event) {
        case (.idle, let .fnDown(withModifiers)):
            guard !withModifiers else {
                state = .interrupted
                return .none
            }
            presses += 1
            state = .pressed(presses)
            return .arm(presses)
        case let (.pressed(number), .held(fired)) where number == fired:
            state = .holding
            return .start
        case (.pressed, .otherKey):
            state = .interrupted
            return .none
        case (.pressed, .fnUp), (.interrupted, .fnUp):
            state = .idle
            return .none
        case (.holding, .fnUp):
            state = .idle
            return .stop
        default:
            // A late timer, keys typed while holding, a repeated fn down.
            return .none
        }
    }

    /// Listening ended some other way (Stop, Escape, a pause): the hold
    /// stays down, but letting go no longer stops anything.
    mutating func release() {
        if state == .holding { state = .interrupted }
    }
}

/// Hold fn to talk, on this Mac: a listen-only event tap that sees fn go
/// down and up in every app, so it needs Input Monitoring, asked for only
/// once Settings turns it on. It never changes or swallows a key. Review
/// sessions never install it, as they never register the global shortcuts.
@Observable @MainActor
final class FnHoldMonitor {
    enum Status: Equatable {
        /// The switch is off.
        case off
        /// On, and fn is being watched.
        case on
        /// On, but Input Monitoring isn't allowed (yet).
        case denied
        /// On in a review session, which never watches keys.
        case reviewSession
        /// On, allowed, but the tap couldn't be made.
        case failed
    }

    static let shared = FnHoldMonitor(allowsRegistration: ReviewSession.identifier == nil)

    private(set) var status = Status.off
    let allowsRegistration: Bool
    /// A hold began: start listening. Returns whether it did, so a hold
    /// that started nothing doesn't stop someone else's listening.
    @ObservationIgnored var onStart: (() -> Bool)?
    /// The hold was let go: stop listening.
    @ObservationIgnored var onStop: (() -> Void)?

    @ObservationIgnored private var gesture = FnHoldGesture()
    @ObservationIgnored private var fnIsDown = false
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var activation: NSObjectProtocol?
    @ObservationIgnored private var enabled = false
    /// Whether Input Monitoring is allowed now, and asking for it.
    @ObservationIgnored private let permitted: () -> Bool
    @ObservationIgnored private let request: () -> Bool
    /// Makes the tap; the checks stand in one that needs no permission.
    @ObservationIgnored private let makeTap: ((FnHoldMonitor) -> Bool)?

    init(allowsRegistration: Bool, permitted: @escaping () -> Bool = { CGPreflightListenEventAccess() },
         request: @escaping () -> Bool = { CGRequestListenEventAccess() }, makeTap: ((FnHoldMonitor) -> Bool)? = nil) {
        self.allowsRegistration = allowsRegistration
        self.permitted = permitted
        self.request = request
        self.makeTap = makeTap
    }

    /// Where Input Monitoring is allowed, in System Settings.
    static let privacySettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!

    /// Watches fn while `enabled`, as Settings has it. `asks` puts up the
    /// system's Input Monitoring request when it hasn't been answered, as
    /// turning the switch on does; at launch it only looks.
    func refresh(enabled: Bool, asks: Bool = false) {
        self.enabled = enabled
        guard enabled else {
            uninstall()
            status = .off
            return
        }
        guard allowsRegistration else {
            uninstall()
            status = .reviewSession
            #if DEBUG
            // A review session's look at the switch's other states, for screenshots.
            if let forced = ProcessInfo.processInfo.environment["OpenlistFnHoldStatus"] {
                status = ["denied": .denied, "on": .on, "failed": .failed][forced] ?? status
            }
            #endif
            return
        }
        var allowed = permitted()
        if !allowed, asks { allowed = request() }
        // Whether it's granted or revoked later, it shows once Openlist is back in front.
        watchActivation()
        guard allowed else {
            uninstall()
            status = .denied
            return
        }
        status = install() ? .on : .failed
    }

    /// Input Monitoring turned off in System Settings while the switch is
    /// on: the tap goes, a hold under way stops, and Settings says so.
    func recheckPermission() {
        guard enabled, allowsRegistration else { return }
        if status == .on, !permitted() {
            uninstall()
            status = .denied
        } else if status == .denied || status == .failed {
            refresh(enabled: true)
        }
    }

    /// Listening ended another way: letting go of fn no longer stops it.
    func listeningEnded() {
        gesture.release()
    }

    /// Permission granted or revoked in System Settings shows here once
    /// Openlist is back in front.
    private func watchActivation() {
        guard activation == nil else { return }
        activation = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.recheckPermission() }
        }
    }

    private func install() -> Bool {
        if let makeTap { return makeTap(self) }
        if tap != nil { return true }
        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<FnHoldMonitor>.fromOpaque(context).takeUnretainedValue()
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            MainActor.assumeIsolated { monitor.receive(type, keyCode: keyCode, flags: flags) }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                          eventsOfInterest: CGEventMask(mask), callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    /// Takes the tap down. A hold under way stops listening, as letting go would.
    private func uninstall() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        fnIsDown = false
        let held = gesture.isHolding
        gesture = FnHoldGesture()
        if held { onStop?() }
    }

    /// An event the tap saw. Internal, so the checks can play keys in.
    func receive(_ type: CGEventType, keyCode: Int64, flags: CGEventFlags) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // macOS turns a tap off when the permission goes, too.
            if permitted() {
                if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            } else {
                recheckPermission()
            }
        case .flagsChanged:
            // fn is key 63; the 🌐 key of newer keyboards reports 179.
            let fn = flags.contains(.maskSecondaryFn)
            if keyCode == 63 || keyCode == 179 {
                guard fn != fnIsDown else { return }
                fnIsDown = fn
                let modifiers = !flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]).isEmpty
                perform(gesture.handle(fn ? .fnDown(withModifiers: modifiers) : .fnUp))
            } else if fnIsDown {
                perform(gesture.handle(.otherKey))
            }
        case .keyDown:
            if fnIsDown { perform(gesture.handle(.otherKey)) }
        default:
            break
        }
    }

    private func perform(_ action: FnHoldGesture.Action) {
        switch action {
        case .none:
            break
        case let .arm(number):
            DispatchQueue.main.asyncAfter(deadline: .now() + FnHoldGesture.threshold) { [weak self] in
                guard let self else { return }
                self.perform(self.gesture.handle(.held(number)))
            }
        case .start:
            if onStart?() != true { gesture.release() }
        case .stop:
            onStop?()
        }
    }
}
