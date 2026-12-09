import AppKit
import SwiftData
import SwiftUI

/// Quick Add's card: the main window's capture card on its own, floating in
/// `QuickCapturePanel`. Return adds the task and closes, Shift-Return adds it
/// and keeps the card for the next, Tab steps the destination and Escape
/// closes, keeping a draft, as they do in the main window.
struct QuickCaptureView: View {
    @Environment(AppEnvironment.self) private var env
    @Query(filter: TaskList.availablePredicate) private var allLists: [TaskList]
    @Query(filter: #Predicate<SidebarSection> { $0.mergedIntoID == nil }) private var sections: [SidebarSection]
    @Query private var labels: [TaskLabel]
    /// For the card's ring, Today's progress, as the sidebar draws it.
    @Query(filter: #Predicate<Block> { $0.trashID == nil && $0.kindRaw == "task" }) private var tasks: [Block]
    @State private var draft: QuickCaptureDraft
    @State private var shown = false
    let animatesPresentation: Bool
    let close: (QuickCapturePanel.Dismissal) -> Void

    init(draft: QuickCaptureDraft, animatesPresentation: Bool = true, close: @escaping (QuickCapturePanel.Dismissal) -> Void) {
        _draft = State(initialValue: draft)
        self.animatesPresentation = animatesPresentation
        self.close = close
    }

    var body: some View {
        // The card reads lists and labels; task counts aren't shown here.
        // Meetings' notes waiting in the Inbox aren't lists to capture into.
        let library = NextLibrary(lists: allLists.filter { !$0.waitsInInbox }, sections: sections, labels: labels, tasks: [])
        let style = env.workbench.style
        let undo: (() -> Void)? = draft.canUndoCapture ? { draft.undoCapture() } : nil
        // The design's popIn, as the window's capture card plays it, at its
        // own speed whatever the Motion setting; with Reduce Motion it only fades.
        let settled = shown || !style.slides || !animatesPresentation
        VStack(spacing: 18) {
            NXCaptureCard<QuickCaptureDraft>(draft: draft, notice: draft.notice, voice: draft.voice, managesVoiceLifecycle: false,
                          onVoiceSave: { [weak draft, weak workbench = env.workbench, close] outcome in
                              guard let draft, let workbench else { return }
                              draft.complete(outcome, workbench: workbench, keepOpen: false, automatically: true, close: close)
                          }, undoCapture: undo, add: { add(opening: $0) },
                          quick: true, ringProgress: todayProgress, attachment: draft.attachedSource,
                          detach: { draft.detachPage() })
                .padding(8)
                .frame(width: 680)
                .nxQuickCaptureCard()
            QuickCaptureHints()
        }
        .frame(width: 680)
        // MacCapture springs in from 0.98, under 200 ms; with Reduce Motion it only fades.
        .scaleEffect(settled ? 1 : 0.98, anchor: .top)
        .opacity(shown || !animatesPresentation ? 1 : 0)
            // Room for the card's shadow in the transparent panel.
            .padding(EdgeInsets(top: 28, leading: 56, bottom: 88, trailing: 56))
            // A click on the shadow closes the card, as one on the backdrop
            // does in the window. Clicks on the margin's clear pixels go to the
            // app below, as they do around Spotlight, and close it by taking
            // the keyboard. Either way the draft waits for the next Quick Add.
            .background { Color.clear.contentShape(Rectangle()).onTapGesture { close(.dismissed) } }
            .background {
                QuickCaptureKeys(perform: { handle($0, lists: library.lists, labels: library.labels) },
                                 undo: draft.captureText.isEmpty ? undo : nil)
            }
            .environment(\.nextLibrary, library)
            .environment(\.nextStyle, style)
            .tint(style.controlTint)
            .animation(style.ease(140), value: draft.notice)
            .onAppear {
                if animatesPresentation {
                    withAnimation(style.slides ? .spring(duration: 0.19, bounce: 0.18) : NXMotion.fade) { shown = true }
                } else { shown = true }
            }
            .onChange(of: draft.captureText) {
                if draft.notice?.failed == true { draft.notice = nil }
            }
            .onChange(of: draft.voice.isActive) {
                if draft.voice.isActive { draft.beginPresentation() }
            }
    }

    /// What's done today of everything Today holds, the ring's fill.
    private var todayProgress: Double {
        let progress = NXTodayProgress.of(tasks.filter { $0.modelContext != nil && !$0.isDeleted }, workbench: env.workbench, now: .now)
        return progress.total == 0 ? 0 : Double(progress.done) / Double(progress.total)
    }

    /// Whether the card took the key; one it didn't goes on to the field.
    private func handle(_ key: QuickCaptureKey, lists: [TaskList], labels: [TaskLabel]) -> Bool {
        let voice = draft.voice
        // The token being typed has its suggestions: ↑ and ↓ move through
        // them, Tab and Return take one, and Escape puts them away.
        if !voice.isActive, draft.spokenTasks.isEmpty, !draft.captureAssist.focusesNote,
           let completion = draft.captureCompletion() {
            switch key {
            case let .move(delta):
                draft.moveCompletion(by: delta, in: completion)
                return true
            case .add, .step:
                if let option = draft.highlightedOption(in: completion) { draft.complete(with: option, in: completion) }
                return true
            case .close:
                draft.dismissCompletion()
                return true
            default:
                break
            }
        }
        switch key {
        case .move:
            return false
        // ⌥↩ opens the note line, and goes between it and the title.
        case .note:
            guard !voice.isActive, draft.spokenTasks.isEmpty else { return false }
            draft.captureAssist.writesNote = true
            draft.captureAssist.focusesNote.toggle()
            return true
        // More than one line copied: a task a line, as rows to add together,
        // or with ⇧, one line for the field.
        case let .paste(text, asOneLine):
            guard !voice.isActive, !draft.captureAssist.focusesNote, CaptureLines.tasks(in: text) != nil else { return false }
            if !asOneLine { draft.takePasted(text) }
            return true
        default:
            break
        }
        switch key {
        // While listening, Return is done speaking; while what was said is
        // read, it skips Apple Intelligence.
        case let .add(opening):
            if voice.isActive {
                if voice.phase == .listening { voice.stop() } else { voice.skipReadingForReview() }
            } else {
                add(opening: opening)
            }
        // ⌥ on its own attaches the page in the browser, or takes it off.
        case .togglePage:
            guard !voice.isActive else { return false }
            draft.toggleFrontPage()
        // The lit destination fades over the chip's 140ms, as in the main window.
        case let .step(delta): draft.cycleCaptureDestination(by: delta, among: lists.map(\.id))
        case .voice:
            voice.toggle(for: draft, lists: lists, labels: labels) { [weak draft, weak workbench = env.workbench, close] outcome in
                guard let draft, let workbench else { return }
                draft.complete(outcome, workbench: workbench, keepOpen: false, automatically: true, close: close)
            }
        // Escape skips the reading, keeping what was said, or stops
        // listening; otherwise it closes the card, its draft and the tasks
        // heard kept for the next Quick Add, as a click away keeps them.
        case .close:
            if voice.phase == .understanding {
                voice.skipReadingForReview()
            } else if voice.isActive {
                voice.cancel()
            } else {
                close(draft.hasCaptureDraft ? .dismissed : .finished)
            }
        case .move, .note, .paste:
            break
        }
        return true
    }

    /// The window's capture's Return, from the same `addCapture`: tokens
    /// alone add nothing, as there, and a failed save says why on the card.
    /// ⇧↵ adds it and opens it in Openlist, as a search hit opens a task.
    private func add(opening: Bool) {
        let outcome = draft.addCapture()
        draft.complete(outcome, workbench: env.workbench, keepOpen: false, close: close)
        guard opening, case let .saved(block, _) = outcome else { return }
        let env = env, id = block.id, listID = block.listID
        DispatchQueue.main.async {
            env.openMainWindow()
            NSApp.activate()
            env.prepareForArrival()
            let workbench = env.workbench
            if let list = env.store.list(id: listID) { workbench.go(workbench.route(for: list)) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { workbench.inspect(id) }
        }
    }
}

extension QuickCaptureDraft {
    func complete(_ outcome: NXCaptureOutcome, workbench: Workbench, keepOpen: Bool, automatically: Bool = false,
                  close: @escaping (QuickCapturePanel.Dismissal) -> Void) {
        let block: Block, opened: [UUID]
        switch outcome {
        case .untitled:
            return
        case let .failed(notice):
            show(notice)
            return
        case let .saved(saved, headings):
            block = saved
            opened = headings
        case let .savedSeveral(blocks, headings, failure):
            let manager = workbench.undoManager ?? fallbackUndoManager
            workbench.separateUndoStep(using: manager)
            manager.beginUndoGrouping()
            workbench.didAddSpoken(blocks, opened: headings, showsTray: false, using: manager)
            workbench.onScheduleReminders?(blocks.map(\.id))
            manager.endUndoGrouping()
            captureUndoManager = manager
            undoWorkbench = workbench
            undoBatch = workbench.log.first?.batch
            captureUndoLabel = manager.undoActionName
            let lists = Set(blocks.map(\.listID))
            let added = "Added \(blocks.count == 1 ? "1 task" : "\(blocks.count) tasks") to "
                + (lists.count == 1 ? store.list(id: blocks[0].listID)?.displayTitle ?? "Inbox" : "\(lists.count) lists")
            if let failure {
                show(failure)
            } else if automatically, !keepOpen, !hasCaptureDraft {
                show(NXCaptureNotice(text: added), closing: { close(.finished) })
            } else if keepOpen || hasCaptureDraft {
                show(NXCaptureNotice(text: added))
            } else {
                AccessibilityNotification.Announcement(added).post()
                close(.finished)
            }
            return
        }
        // The main window takes the task in as it does its own captures,
        // Undo and Changes included, folding again what the capture opened.
        workbench.didQuickAdd(block, opened: opened)
        workbench.onScheduleReminders?([block.id])
        let added = "Added to \(store.list(id: block.listID)?.displayTitle ?? "Inbox")"
        if !keepOpen {
            AccessibilityNotification.Announcement(added).post()
            close(.finished)
            return
        }
        clearCaptureText()
        show(NXCaptureNotice(text: added))
    }

    /// Shows a failure until the text changes, and what was added for two seconds.
    func show(_ notice: NXCaptureNotice, closing: (() -> Void)? = nil) {
        noticeTask?.cancel()
        noticeTask = nil
        self.notice = notice
        noticeRevision += 1
        AccessibilityNotification.Announcement(notice.text).post()
        guard !notice.failed else { return }
        let revision = noticeRevision
        let generation = voice.generation
        noticeTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(closing == nil ? 2 : 3)) }
            catch { return }
            guard let self, self.noticeRevision == revision, self.voice.generation == generation, !self.voice.isActive else { return }
            self.noticeTask = nil
            self.notice = nil
            if !self.hasCaptureDraft { closing?() }
        }
    }
}

/// Quick Add's own draft, so its half-typed text never meets the main
/// window's capture. It files into Inbox unless what opened it chose a list.
@Observable @MainActor
final class QuickCaptureDraft: NXCaptureDraft {
    @ObservationIgnored let store: Store
    @ObservationIgnored let settings: AppSettings
    var captureText = "" {
        didSet { if captureText != oldValue { invalidateFeedback() } }
    }
    var captureListID: UUID? {
        didSet { if captureListID != oldValue { invalidateFeedback() } }
    }
    let captureLabelID: UUID? = nil
    var spokenTasks: [SpokenTask] = [] {
        didSet { invalidateFeedback() }
    }
    var captureNote = "" {
        didSet { if captureNote != oldValue { invalidateFeedback() } }
    }
    var captureAssist = CaptureAssist()
    var notice: NXCaptureNotice?
    @ObservationIgnored private var noticeRevision = 0
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private let fallbackUndoManager = UndoManager()
    @ObservationIgnored private var captureUndoManager: UndoManager?
    @ObservationIgnored private weak var undoWorkbench: Workbench?
    private var undoBatch: Int?
    private var captureUndoLabel: String?
    /// Quick Add's own voice capture.
    let voice = VoiceCapture()
    /// The Today widget asked for a task due today.
    private var dueToday = false
    /// The browser page attached to what Quick Add saves ("From Safari"),
    /// or what another app shared; nil for a plain quick capture.
    private(set) var attachedSource: TaskSource?

    /// Where the tasks Quick Add saves come from: the page attached or the
    /// app that shared, else quick capture itself.
    var captureSource: TaskSource? { attachedSource ?? .quickCapture }

    /// Attaches the page `url` titled `title` that `appName` ("Safari") has
    /// in front, as ⌥ does in MacCapture; tasks added keep it as their source.
    func attachBrowserPage(title: String?, url: URL?, appName: String? = nil) {
        attachedSource = .browser(title: title, url: url, appName: appName)
    }

    /// Takes the attached page off (its ×), until ⌥ asks for it again.
    func detachPage() {
        attachedSource = nil
        pageDeclined = true
        pageGeneration += 1
    }

    /// The app in front when the card opened, whose page ⌥ attaches.
    @ObservationIgnored private(set) weak var frontApp: NSRunningApplication?
    /// The page was taken off, so it doesn't come back by itself.
    @ObservationIgnored private var pageDeclined = false
    /// Moves on whenever the page asked for is no longer wanted (taken off,
    /// the card closed, another asked for), so a browser's late answer
    /// attaches nothing.
    @ObservationIgnored private var pageGeneration = 0

    /// The card opens over `app`. A page attached from another browser
    /// gives way to this one's, unless the person took it off; one the
    /// Share sheet gave stays. Over a browser the page attaches by default.
    func opens(over app: NSRunningApplication?) {
        if app?.processIdentifier != frontApp?.processIdentifier {
            // The last app's page, attached or still being asked for, isn't this one's.
            pageGeneration += 1
            if attachedSource?.kind == .browser { attachedSource = nil }
        }
        frontApp = app
        if FrontBrowser.isBrowser(app) { attachFrontPage(automatically: true) }
    }

    /// Attaches the front browser's page, by default when the card opens
    /// over a browser, unless it was taken off this time.
    func attachFrontPage(automatically: Bool) {
        if automatically, pageDeclined || attachedSource != nil { return }
        pageGeneration += 1
        let generation = pageGeneration
        let app = frontApp
        Task { @MainActor [weak self] in
            guard let page = await FrontBrowser.page(of: app), let self, self.pageGeneration == generation else { return }
            self.pageDeclined = false
            self.attachedSource = page.source
        }
    }

    /// ⌥: the page on or off.
    func toggleFrontPage() {
        if attachedSource?.kind == .browser {
            detachPage()
        } else {
            pageDeclined = false
            attachFrontPage(automatically: false)
        }
    }

    var canUndoCapture: Bool {
        guard notice != nil, !voice.isActive, let undoBatch, let undoWorkbench,
              undoWorkbench.log.first?.batch == undoBatch else { return false }
        _ = undoWorkbench.canUndo
        return captureUndoManager?.canUndo == true && captureUndoManager?.undoActionName == captureUndoLabel
    }

    func undoCapture() {
        guard canUndoCapture, let captureUndoManager else { return }
        let keepsFailure = notice?.failed == true
        invalidateFeedback()
        captureUndoManager.undo()
        undoBatch = nil
        self.captureUndoManager = nil
        if !keepsFailure { show(NXCaptureNotice(text: "Undid added tasks")) }
    }

    func beginPresentation() { invalidateFeedback() }

    func endPresentation() {
        invalidateFeedback()
        // A page the browser hasn't answered with yet isn't wanted now.
        pageGeneration += 1
        // A page attached to a draft that was added, or emptied, goes with it.
        if !hasCaptureDraft { attachedSource = nil }
        voice.preserveForReview()
        voice.applicationResignedActive()
    }

    private func invalidateFeedback() {
        noticeTask?.cancel()
        noticeTask = nil
        noticeRevision += 1
        if notice?.failed == false { notice = nil }
    }

    /// A task with no date of its own is due today when the Today widget
    /// asked for one, or while new tasks go to Today.
    var captureForToday: Bool { dueToday || settings.defaultDestination == .today }

    init(store: Store, settings: AppSettings, request: QuickCaptureRequest) {
        self.store = store
        self.settings = settings
        fallbackUndoManager.groupsByEvent = false
        captureListID = store.inboxList()?.id
        apply(request)
    }

    /// Aims the draft where `request` asks, keeping its text: Inbox with no
    /// date when it names no list and doesn't ask for today.
    func apply(_ request: QuickCaptureRequest) {
        guard !request.listens || !hasCaptureDraft else { return }
        let chosen = store.list(id: request.listID).flatMap { $0.isEffectivelyArchived ? nil : $0 }
        captureListID = chosen?.id ?? store.inboxList()?.id
        dueToday = request.dueToday
        if let text = request.text {
            takeShared(text, note: request.note)
            // Shared through Services or the Share sheet, with the link it came from.
            let link = request.note.flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            attachedSource = .shareSheet(url: link.flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil })
        }
    }
}

/// The keys Quick Add's card answers.
enum QuickCaptureKey {
    case add(keepOpen: Bool)
    case step(Int)
    /// ⌥⌘R: speak tasks, or stop listening.
    case voice
    case close
    /// ↓ or ↑, through the suggestions.
    case move(Int)
    /// ⌥↩: the note line, and back.
    case note
    /// ⌘V, or ⇧⌘V `asOneLine`, with the text copied.
    case paste(String, asOneLine: Bool)
    /// ⌥ pressed and let go on its own: the browser's page, attached or not.
    case togglePage
}

/// Return, Shift-Return, Tab, Escape, ⌥⌘R and ⌘W for the panel's card, and
/// ↑, ↓, ⌥↩ and ⌘V where it has a use for them, taken before its text field
/// sees them, as the main window's key monitor does for its capture.
private struct QuickCaptureKeys: NSViewRepresentable {
    let perform: (QuickCaptureKey) -> Bool
    var undo: (() -> Void)?

    func makeNSView(context: Context) -> NSView {
        let view = KeyHostView()
        context.coordinator.view = view
        context.coordinator.install()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.perform = perform
        context.coordinator.undo = undo
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    func makeCoordinator() -> Coordinator { Coordinator(perform: perform, undo: undo) }

    @MainActor
    final class Coordinator {
        var perform: (QuickCaptureKey) -> Bool
        var undo: (() -> Void)?
        weak var view: NSView?
        private var monitor: Any?

        init(perform: @escaping (QuickCaptureKey) -> Bool, undo: (() -> Void)?) {
            self.perform = perform
            self.undo = undo
        }

        /// ⌥ is down with nothing pressed since, so letting it go toggles the page.
        private var optionAlone = false

        func install() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
                guard let self else { return event }
                if event.type == .flagsChanged {
                    MainActor.assumeIsolated { self.flagsChanged(event) }
                    return event
                }
                let handled = MainActor.assumeIsolated {
                    self.optionAlone = false
                    return self.handle(event)
                }
                return handled ? nil : event
            }
        }

        private func flagsChanged(_ event: NSEvent) {
            guard let window = view?.window, event.window === window else { return }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if flags == .option {
                optionAlone = true
            } else {
                if flags.isEmpty, optionAlone { _ = perform(.togglePage) }
                optionAlone = false
            }
        }

        func uninstall() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let window = view?.window, event.window === window else { return false }
            // An input method's marked text keeps Return, Tab and Escape.
            if (window.firstResponder as? NSTextInputClient)?.hasMarkedText() == true { return false }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "z", let undo {
                undo()
                return true
            }
            let key: QuickCaptureKey
            let chars = event.charactersIgnoringModifiers?.lowercased()
            switch event.keyCode {
            case 36, 76:
                guard !flags.contains(.command) else { return false }
                key = flags == .option ? .note : .add(keepOpen: flags.contains(.shift))
            case 48:
                key = .step(flags.contains(.shift) ? -1 : 1)
            case 53:
                key = .close
            case 125, 126:
                guard flags.isEmpty || flags == .shift else { return false }
                key = .move(event.keyCode == 125 ? 1 : -1)
            default:
                if flags == [.command, .option], chars == "r" {
                    key = .voice
                } else if chars == "v", flags == .command || flags == [.command, .shift] {
                    guard let text = NSPasteboard.general.string(forType: .string) else { return false }
                    let oneLine = flags.contains(.shift)
                    guard perform(.paste(text, asOneLine: oneLine)) else { return false }
                    // ⇧⌘V: the lines go in where the caret is, as one.
                    if oneLine, let field = window.firstResponder as? NSTextView {
                        field.insertText(NextKeyHandler.oneLine(text), replacementRange: field.selectedRange())
                    }
                    return true
                } else {
                    guard flags == .command, chars == "w" else { return false }
                    key = .close
                }
            }
            return perform(key)
        }
    }

    /// Takes no clicks; it only lends the monitor its window.
    private final class KeyHostView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// MacCapture's hint bar under the card: what ⌥, @, #, ! and pasting do.
private struct QuickCaptureHints: View {
    var body: some View {
        HStack(spacing: 22) {
            Text("⌥ attaches the page you’re on")
            hint("@", "list")
            hint("#", "label")
            hint("!", "flag")
            Text("paste lines for many tasks")
        }
        .font(.system(size: NXType.body))
        .foregroundStyle(NX.textSecondary)
        .lineLimit(1)
        .padding(.vertical, 14)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(NX.captureHintFill)
                shape.strokeBorder(NX.panelRim, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func hint(_ key: String, _ words: String) -> some View {
        HStack(spacing: 4) {
            Text(key).fontWeight(.semibold).foregroundStyle(NX.ink)
            Text(words)
        }
    }
}

extension NX {
    /// The hint bar's glass, white at 75%.
    static let captureHintFill = dynamicAlpha(light: (0xFFFFFF, 0.75), dark: (0x1C1C1E, 0.85))
    /// Quick capture's drop, `0 30px 80px rgba(30,30,60,.25)`.
    static let captureShadow = dynamicAlpha(light: (0x1E1E3C, 0.25), dark: (0x000000, 0.6))
}

extension View {
    /// MacCapture's card: white at 90% over a blur, a white rim, 24pt corners.
    func nxQuickCaptureCard() -> some View {
        background {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(NX.panel)
                shape.strokeBorder(NX.panelRim, lineWidth: 1)
            }
            .shadow(color: NX.captureShadow, radius: 40, y: 30)
        }
    }
}
