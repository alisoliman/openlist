//
//  NextOverlays.swift
//  openlist
//

import AppKit
import SwiftData
import SwiftUI

/// What the overlays and the key monitor share: the search session behind the
/// search card, and the keyboard focus to hand back once the last overlay closes.
@Observable @MainActor
final class NXOverlayState {
    @ObservationIgnored let search = SearchSession()
    /// Why the chosen result can't open, shown until the search changes.
    var searchUnavailable: String?
    /// Which of the search card's two stops has the keyboard, which Tab moves.
    var searchFocus: NXSearchFocus = .field
    /// The search Return was pressed on before its results arrived, with no
    /// listed row chosen: its first result opens once it's in.
    @ObservationIgnored var pendingSearchOpen: SearchOptions?
    /// The shell's key-handling view, whose window the overlays borrow focus from.
    @ObservationIgnored weak var host: NSView?
    /// The sidebar's frame in the window, which the shell reports: the
    /// overlays dim only the main pane, so a field there is never theirs.
    @ObservationIgnored var sidebarFrame: CGRect = .zero
    @ObservationIgnored private weak var returnView: NSView?
    @ObservationIgnored private var returnRange: NSRange?
    @ObservationIgnored private var activation = 0
    @ObservationIgnored private var rememberedActivation = 0

    /// A command or result is about to navigate or inspect a task, so the
    /// caret must not jump back into a field that is being replaced.
    func willNavigate() { activation &+= 1 }

    /// Notes the first responder as the first overlay opens. A text field's
    /// responder is the window's shared field editor, which the overlay's own
    /// field is about to borrow, so the field it edits is kept instead.
    func rememberFocus() {
        guard let window = host?.window else { return }
        let responder = window.firstResponder
        if let editor = responder as? NSTextView, editor.isFieldEditor {
            returnView = editor.delegate as? NSView
        } else {
            returnView = responder as? NSView
        }
        returnRange = (responder as? NSTextView)?.selectedRange()
        rememberedActivation = activation
    }

    /// Whether the window's field editor is editing a field in the sidebar,
    /// such as a list's or section's name, rather than one in the main pane.
    func editsSidebarField() -> Bool {
        guard sidebarFrame.width > 0, let window = host?.window,
              let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
              let field = editor.delegate as? NSView else { return false }
        let x = field.convert(field.bounds, to: nil).midX
        return x >= sidebarFrame.minX && x <= sidebarFrame.maxX
    }

    /// Returns focus to the remembered view and selection when the overlay
    /// closed in place; otherwise to the window, so the shell gets the keys.
    func restoreFocus() {
        defer {
            returnView = nil
            returnRange = nil
        }
        guard let window = host?.window else { return }
        guard rememberedActivation == activation, let view = returnView, view.window === window,
              window.makeFirstResponder(view) else {
            window.makeFirstResponder(nil)
            return
        }
        let text = view as? NSTextView ?? (view as? NSControl)?.currentEditor() as? NSTextView
        if let text, let range = returnRange, NSMaxRange(range) <= (text.string as NSString).length {
            text.setSelectedRange(range)
        }
    }
}

/// Capture, search and the command palette. Only one shows at a time; the
/// key monitor drives their arrows, Return, Tab and Escape.
struct NextOverlays: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let overlays: NXOverlayState

    var body: some View {
        let workbench = env.workbench
        let navigator = env.navigator
        ZStack(alignment: .top) {
            if workbench.captureOpen {
                NXOverlayBackdrop(top: 96, close: { workbench.closeCapture(keepsDraft: true) }) {
                    NXCaptureCard(draft: workbench, notice: workbench.captureNotice, voice: workbench.voice,
                                  onVoiceSave: { [weak workbench] in workbench?.completeCapture($0, keepOpen: false) },
                                  add: { _ = workbench.createFromCapture(keepOpen: $0) })
                        .animation(style.ease(140), value: workbench.captureNotice)
                        .onChange(of: workbench.captureText) {
                            if workbench.captureNotice != nil { workbench.captureNotice = nil }
                        }
                }
            } else if navigator.isCommandPaletteOpen {
                NXOverlayBackdrop(top: 84, close: { navigator.isCommandPaletteOpen = false }) {
                    NXPaletteCard(overlays: overlays)
                }
            }
        }
        // The design's fadeIn and popIn play at their own speeds whatever the
        // Motion setting, which paces only rows, screens and the inspector.
        .animation(NX.ease(140), value: workbench.captureOpen)
        .animation(NX.ease(140), value: navigator.isSearchOpen)
        .animation(NX.ease(140), value: navigator.isCommandPaletteOpen)
        // Switching straight from one overlay to another keeps the first
        // remembered responder: the flags only all drop on the final close.
        .onChange(of: workbench.captureOpen || navigator.isSearchOpen || navigator.isCommandPaletteOpen) { wasOpen, isOpen in
            if isOpen && !wasOpen { overlays.rememberFocus() }
            if wasOpen && !isOpen { overlays.restoreFocus() }
        }
        .onChange(of: navigator.isCommandPaletteOpen) { _, isOpen in
            guard isOpen else { return }
            if workbench.gPressedAt != nil { workbench.endGoChord() }
            workbench.paletteQuery = ""
            workbench.paletteIndex = 0
            navigator.isSearchOpen = false
            if workbench.captureOpen { workbench.closeCapture(keepsDraft: true) }
        }
        .onChange(of: navigator.isSearchOpen) { _, isOpen in
            guard isOpen else { return }
            if workbench.gPressedAt != nil { workbench.endGoChord() }
            workbench.searchQuery = ""
            workbench.searchIndex = 0
            // ⌘K finds done tasks too, after the open ones.
            workbench.searchIncludesCompleted = true
            workbench.commandPicksList = false
            overlays.searchFocus = .field
            navigator.isCommandPaletteOpen = false
            if workbench.captureOpen { workbench.closeCapture(keepsDraft: true) }
        }
    }
}

/// The search card's two stops, between which Tab moves.
enum NXSearchFocus: Hashable {
    case field, completed
}

/// The dim backdrop (click closes) and the popping card.
private struct NXOverlayBackdrop<Card: View>: View {
    @Environment(\.nextStyle) private var style
    let top: CGFloat
    let close: () -> Void
    @ViewBuilder var card: () -> Card
    @State private var shown = false

    var body: some View {
        // The design's popIn; with Reduce Motion the card only fades.
        let settled = shown || !style.slides
        ZStack(alignment: .top) {
            NX.scrim
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
            card()
                .nxOverlayCard()
                .padding(.horizontal, 20)
                .padding(.top, top)
                .scaleEffect(settled ? 1 : 0.97, anchor: .top)
                .offset(y: settled ? 0 : -4)
                .opacity(shown ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The design's fadeIn as it opens; closed, it goes at once, card and all.
        .transition(.asymmetric(insertion: .opacity, removal: .identity))
        .onAppear { withAnimation(NX.ease(180)) { shown = true } }
    }
}

extension View {
    /// The overlay card's surface: the design's 14pt card with its hairline and
    /// `0 30px 70px` drop, in the window's overlays and the Quick Add panel alike.
    func nxOverlayCard() -> some View {
        background(NX.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(NXHairlineBorder(RoundedRectangle(cornerRadius: 14, style: .continuous), NX.overlayEdge))
            .shadow(color: NX.overlayShadow, radius: 35, y: 30)
    }
}

/// Puts the caret in an overlay's field once it is on screen.
private struct NXAutofocus: ViewModifier {
    @FocusState private var focused: Bool
    var refocus: AnyHashable = 0
    /// Puts the caret after the text a task heard by voice filled the field
    /// with, where focusing a field selects all of it.
    var caretAtEnd = false

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .onAppear {
                DispatchQueue.main.async {
                    focused = true
                    guard caretAtEnd else { return }
                    Self.moveCaretToEnd()
                }
            }
            // Back from a chip, a suggestion or the note line, the caret goes
            // after what's typed, where focusing the field would select it all.
            .onChange(of: refocus) { _, _ in
                focused = true
                Self.moveCaretToEnd()
            }
    }

    /// Once the field has made its own selection.
    private static func moveCaretToEnd() {
        DispatchQueue.main.async {
            // Quick Add's panel is key without making Openlist active.
            let window = NSApp.windows.first(where: \.isKeyWindow)
            guard let editor = window?.firstResponder as? NSTextView, editor.isFieldEditor else { return }
            editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        }
    }
}

/// Reports how far the field editor over this view has scrolled its line
/// sideways, which it does to keep the caret in view once the text is wider
/// than the field, so a copy drawn over the field can follow it.
struct NXFieldScroll: NSViewRepresentable {
    let changed: (CGFloat) -> Void

    func makeNSView(context: Context) -> ScrollReader {
        let view = ScrollReader()
        view.changed = changed
        return view
    }

    func updateNSView(_ nsView: ScrollReader, context: Context) {
        nsView.changed = changed
    }

    final class ScrollReader: NSView {
        var changed: ((CGFloat) -> Void)?
        private var observers: [NSObjectProtocol] = []
        private var offset: CGFloat = 0

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard window != nil else { return }
            let center = NotificationCenter.default
            // The field editor's clip view moves its bounds as it scrolls.
            observers.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: nil,
                                                queue: .main) { [weak self] note in
                // Delivered on the main queue; only the posting object crosses in.
                nonisolated(unsafe) let object = note.object
                MainActor.assumeIsolated {
                    guard let self, let clip = object as? NSClipView, clip.window === self.window,
                          let editor = clip.documentView as? NSTextView, editor.isFieldEditor,
                          let field = editor.delegate as? NSTextField, self.covers(field) else { return }
                    self.report(clip.bounds.minX)
                }
            })
            // Once it stops editing, the field draws its text from the start again.
            observers.append(center.addObserver(forName: NSControl.textDidEndEditingNotification, object: nil,
                                                queue: .main) { [weak self] note in
                nonisolated(unsafe) let object = note.object
                MainActor.assumeIsolated {
                    guard let self, let field = object as? NSTextField, self.covers(field) else { return }
                    self.report(0)
                }
            })
        }

        isolated deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }

        private func covers(_ field: NSTextField) -> Bool {
            guard let window, field.window === window else { return false }
            return field.convert(field.bounds, to: nil).intersects(convert(bounds, to: nil))
        }

        private func report(_ x: CGFloat) {
            let x = max(0, x)
            guard x != offset else { return }
            offset = x
            changed?(x)
        }
    }
}

// MARK: - Capture

// The draft a capture card types into (`NXCaptureDraft`) and what saving it
// makes of it are UI-free and shared with the phone (CaptureDraft.swift).

/// The main window's capture, which `openCapture` fills for the current screen.
extension Workbench: NXCaptureDraft {}

/// The design's capture card, over the main window or in the Quick Add panel.
/// Its host handles Return, Tab and Escape; `add` is what Return and ⇧↩ do,
/// offered to assistive technologies as the field's actions. With `voice`,
/// a mic at the field's end listens for tasks said instead of typed: the
/// card shows what it hears, then one task in the field or several as rows.
struct NXCaptureCard<Draft: NXCaptureDraft>: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    @Environment(\.colorScheme) private var scheme
    @Bindable var draft: Draft
    var notice: NXCaptureNotice?
    var voice: VoiceCapture?
    var managesVoiceLifecycle = true
    var onVoiceSave: ((NXCaptureOutcome) -> Void)?
    var undoCapture: (() -> Void)?
    var add: ((_ keepOpen: Bool) -> Void)?
    /// Mac quick capture's card (MacCapture): a larger field with tokens in
    /// their wash, the page attached from the browser, and a footer with the
    /// list, the day and ↵ add / ⇧↵ add and open.
    var quick = false
    /// Quick capture's ring: Today's progress, as the sidebar's ring.
    var ringProgress: Double = 0
    /// The browser page the task will keep as its source ("From Safari").
    var attachment: TaskSource?
    /// The attachment's ×.
    var detach: (() -> Void)?
    @State private var refocus = 0
    /// How far the field has scrolled its text to keep the caret in view.
    @State private var scroll: CGFloat = 0
    /// The note line has the keyboard, which ⌥↩ moves to it and back.
    @FocusState private var noteFocused: Bool
    /// The typed draft is back once the rows above it were added: the caret
    /// goes after it, rather than selecting it all for typing to replace.
    @State private var returnsFromRows = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let voice, voice.isActive {
                NXVoicePanel(voice: voice, stop: toggleVoice)
            } else if !draft.spokenTasks.isEmpty {
                heard
            } else {
                typing(draft.captureParse())
            }

            if let failure = voiceFailure {
                NXVoiceFailureLine(failure: failure)
                    .padding(EdgeInsets(top: 0, leading: 46, bottom: 12, trailing: 18))
                    .transition(.opacity)
            } else if let notice, notice.failed {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: NXType.caption, weight: .semibold))
                    Text(notice.text).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: NXType.caption, weight: .medium))
                .foregroundStyle(NX.redText)
                .padding(EdgeInsets(top: 0, leading: 46, bottom: 12, trailing: 18))
                .transition(.opacity)
            }

            if quick {
                if let attachment, attachment.kind == .browser, draft.spokenTasks.isEmpty, voice?.isActive != true {
                    NXCaptureAttachment(source: attachment, detach: detach)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 10)
                        .transition(NXMotion.transition(.asymmetric(
                            insertion: .offset(y: -8).combined(with: .opacity),
                            removal: .scale(scale: 0.96, anchor: .top).combined(with: .opacity)), style))
                }
                quickFooter
            } else {
                destinations
                    .padding(.vertical, 10)
                    .background(NX.ink(0.02))
                    .overlay(alignment: .top) { NXHairline(NX.border) }
            }
        }
        .frame(maxWidth: quick ? 680 : 600)
        .animation(NXMotion.state(style), value: attachment)
        .onChange(of: draft.captureText) {
            voice?.dismissFailure()
            // A suggestion highlighted further down starts again from the top.
            if draft.captureAssist.completionIndex != 0 { draft.captureAssist.completionIndex = 0 }
        }
        // ⌥↩ moves the keyboard between the title and the note line.
        .onChange(of: draft.captureAssist.focusesNote) { _, toNote in
            if toNote { noteFocused = true } else if noteFocused { noteFocused = false; refocus += 1 }
        }
        .onChange(of: noteFocused) { _, focused in
            if draft.captureAssist.focusesNote != focused { draft.captureAssist.focusesNote = focused }
        }
        .onChange(of: draft.spokenTasks.isEmpty) { _, empty in returnsFromRows = empty && !draft.captureText.isEmpty }
        .onDisappear { if managesVoiceLifecycle { voice?.cancel() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if managesVoiceLifecycle { voice?.applicationResignedActive() }
        }
    }

    /// The field and the chips for what it saves.
    @ViewBuilder private func typing(_ parse: CaptureParse) -> some View {
        if quick { quickTyping(parse) } else { windowTyping(parse) }
    }

    /// The window's capture: the dashed ring, the field and its chips.
    @ViewBuilder private func windowTyping(_ parse: CaptureParse) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Circle()
                .strokeBorder(NX.ink(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [2.6, 2.2]))
                .frame(width: 17, height: 17)
                .padding(.top, 3)
            ZStack(alignment: .leading) {
                TextField("", text: $draft.captureText)
                    .textFieldStyle(.plain)
                    .font(.system(size: NXType.headline))
                    .foregroundStyle(.clear)
                    .modifier(NXAutofocus(refocus: refocus, caretAtEnd: voice?.filledField == true || returnsFromRows))
                    .accessibilityLabel("New task")
                    .accessibilityHint("Type the task. \(readsDates ? "A date, #label" : "A #label"), @list, !priority or ~estimate in the text is read as you type, as in \(example).")
                    .accessibilityIdentifier("capture.title")
                    .accessibilityActions {
                        if let add {
                            Button("Add Task") { add(false) }
                            Button("Add Task and Keep Capture Open") { add(true) }
                        }
                    }
                // The tinted copy of the field's text, which scrolls with it
                // once the text is wider than the card. Over the field, so a
                // selection's highlight shows under the text, not over it.
                // VoiceOver reads the field.
                styled(parse)
                    .font(.system(size: NXType.headline))
                    .lineLimit(1)
                    .fixedSize()
                    .offset(x: -scroll)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(height: 24)
            .background { NXFieldScroll { scroll = $0 } }
            .clipped()
            Button(action: toggleNote) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: NXType.callout, weight: .medium))
                    .foregroundStyle(writesNote ? NX.ink : NX.ink(0.45))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NXPressStyle())
            .help(writesNote ? "Back to the title (⌥↩)" : "Add a note (⌥↩)")
            .accessibilityLabel(writesNote ? "Back to the title" : "Add a note")
            if voice != nil {
                Button(action: toggleVoice) {
                    Image(systemName: "mic")
                        .font(.system(size: NXType.body, weight: .medium))
                        .foregroundStyle(NX.ink(0.45))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NXPressStyle())
                .help("Say Tasks (⌥⌘R)")
                .accessibilityLabel("Say tasks")
                .accessibilityHint("Listens for one or more tasks, with their dates, lists and labels.")
            }
        }
        .padding(EdgeInsets(top: 16, leading: 18, bottom: 6, trailing: 18))

        if let completion = draft.captureCompletion() {
            NXCaptureSuggestions(completion: completion, highlighted: draft.highlightedOption(in: completion)) { option in
                draft.complete(with: option, in: completion)
                refocus += 1
            }
            .padding(EdgeInsets(top: 0, leading: 40, bottom: 4, trailing: 18))
            .transition(.opacity)
        }

        if writesNote {
            TextField("Add a note…", text: $draft.captureNote, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.textSecondary)
                .lineLimit(1...6)
                .focused($noteFocused)
                .accessibilityLabel("Note")
                .accessibilityHint("Saved under the task. Option-Return goes back to the title.")
                .accessibilityIdentifier("capture.note")
                .padding(EdgeInsets(top: 2, leading: 46, bottom: 4, trailing: 18))
        }

        NXFlow(spacing: 6) {
            ForEach(chips(parse)) { chip in
                if let raw = chip.raw {
                    NXCaptureTokenChip(chip: chip) { draft.keepAsText(raw); refocus += 1 }
                } else {
                    NXChip(chip: chip, fresh: chip.pops != .never)
                }
            }
        }
        .frame(minHeight: 22, alignment: .leading)
        .padding(EdgeInsets(top: 6, leading: 46, bottom: 12, trailing: 18))
    }

    /// MacCapture's field: the Today ring, the 20pt line with its tokens in
    /// their wash, and the mic, 60pt tall; the note line and the suggestions
    /// for an @ word under it, as in the window's.
    @ViewBuilder private func quickTyping(_ parse: CaptureParse) -> some View {
        HStack(alignment: .center, spacing: 12) {
            NXProgressRing(progress: ringProgress, color: NX.ink, size: 20)
                .accessibilityHidden(true)
            ZStack(alignment: .leading) {
                TextField("", text: $draft.captureText)
                    .textFieldStyle(.plain)
                    .font(.system(size: NXType.field))
                    .kerning(-0.2)
                    .foregroundStyle(.clear)
                    .modifier(NXAutofocus(refocus: refocus, caretAtEnd: voice?.filledField == true || returnsFromRows))
                    .accessibilityLabel("New task")
                    .accessibilityHint("Type the task. \(readsDates ? "A date, " : "")@list, #label or ! for the flag in the text is read as you type.")
                    .accessibilityIdentifier("capture.title")
                    .accessibilityActions {
                        if let add {
                            Button("Add Task") { add(false) }
                            Button("Add Task and Open It") { add(true) }
                        }
                    }
                styled(parse)
                    .font(.system(size: NXType.field))
                    .kerning(-0.2)
                    .lineLimit(1)
                    .fixedSize()
                    .offset(x: -scroll)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    // Tokens take their wash as they're read.
                    .animation(NX.ease(160), value: parse.segments.map { $0.kind?.rawValue ?? "" })
            }
            .frame(height: 30)
            .background { NXFieldScroll { scroll = $0 } }
            .clipped()
            if voice != nil {
                Button(action: toggleVoice) {
                    Image(systemName: "mic").font(.system(size: NXGlyph.bar))
                }
                .buttonStyle(NXIconButtonStyle(size: 40, radius: 20))
                .help("Dictate  ⌃⇧⌥Space")
                .accessibilityLabel("Dictate")
                .accessibilityHint("Listens for one or more tasks, with their dates, lists and labels.")
            }
        }
        .frame(height: 60)
        .padding(.leading, 18)
        .padding(.trailing, 10)

        if let completion = draft.captureCompletion() {
            NXCaptureSuggestions(completion: completion, highlighted: draft.highlightedOption(in: completion)) { option in
                draft.complete(with: option, in: completion)
                refocus += 1
            }
            .padding(EdgeInsets(top: 0, leading: 50, bottom: 8, trailing: 18))
            .transition(.opacity)
        }

        if writesNote {
            TextField("Add a note…", text: $draft.captureNote, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: NXType.subhead))
                .foregroundStyle(NX.textSecondary)
                .lineLimit(1...6)
                .focused($noteFocused)
                .accessibilityLabel("Note")
                .accessibilityHint("Saved under the task. Option-Return goes back to the title.")
                .accessibilityIdentifier("capture.note")
                .padding(EdgeInsets(top: 0, leading: 50, bottom: 10, trailing: 18))
        }
    }

    /// A token's wash and words in quick capture: a list in its own colour,
    /// a day or time in the ink's well, the rest a fainter well.
    private func quickWash(_ kind: CaptureParse.Kind, segment: String) -> (fill: Color, text: Color) {
        switch kind {
        case .list:
            let name = segment.drop { $0 == "@" || $0 == "#" }.lowercased()
            if let list = library.lists.first(where: { $0.displayTitle.lowercased() == name })
                ?? library.lists.first(where: { $0.displayTitle.lowercased().hasPrefix(name) }) {
                return (list.nxColor.opacity(0.12), NXListTone.text(list.displayAccentHex))
            }
            return (well(0.08), NX.ink)
        case .date, .time, .repeatRule: return (well(0.12), NX.ink)
        case .priority: return (Color(red: 194 / 255, green: 54 / 255, blue: 47 / 255).opacity(scheme == .dark ? 0.2 : 0.08), NX.deadline)
        default: return (well(0.08), NX.ink)
        }
    }

    /// The ink's well as a plain colour: the token renderer would read a
    /// dynamic one in the system's appearance rather than the card's.
    private func well(_ opacity: Double) -> Color {
        scheme == .dark ? Color.white.opacity(opacity)
            : Color(red: 17 / 255, green: 18 / 255, blue: 20 / 255).opacity(opacity)
    }

    /// MacCapture's footer: the list and day the task goes to, then ↵ add
    /// and ⇧↵ add and open, or what was just added, with Undo.
    private var quickFooter: some View {
        let parse = draft.captureParse()
        let snapshot = draft.capturePreview(parse)
        let listID = draft.litCaptureDestinationID ?? draft.captureListID ?? library.inbox?.id
        let list = library.list(listID)
        let when = TaskWhen(date: snapshot.date, includesTime: snapshot.includesTime, isEvening: snapshot.isEvening,
                            isSomeday: snapshot.isSomeday)
        let typed = !draft.captureText.trimmingCharacters(in: .whitespaces).isEmpty || !draft.spokenTasks.isEmpty
        return HStack(spacing: 16) {
            if let list {
                Menu {
                    ForEach(library.lists) { option in
                        Button(option.displayTitle) {
                            draft.chooseCaptureDestination(option.id)
                            refocus += 1
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        NXListIcon(list: list, size: 13)
                        Text(list.displayTitle)
                    }
                    // Room for the hover well, which reaches out past the words.
                    .padding(.horizontal, 6)
                    .frame(height: 24)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(NXPressable(.well(8)))
                .fixedSize()
                .padding(.horizontal, -6)
                .help("Where it goes (⇥ for the next list)")
                .accessibilityLabel("List: \(list.displayTitle)")
            }
            HStack(spacing: 6) {
                Image(systemName: "calendar").font(.system(size: NXType.callout))
                Text(when.hasDay || when.isSomeday ? when.label() : "No date")
                    .monospacedDigit()
                    .contentTransition(NXMotion.number(style))
                    .animation(NXMotion.state(style), value: when.label())
            }
            .accessibilityElement(children: .combine)
            if snapshot.isFlagged || snapshot.priority != .none {
                Image(systemName: "flag.fill").font(.system(size: NXType.callout)).foregroundStyle(NX.deadline)
                    .accessibilityLabel("Flagged")
            }
            ForEach(snapshot.labels, id: \.self) { Text("#\($0)") }
            Spacer(minLength: 8)
            if let notice, !notice.failed {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: NXType.callout))
                    Text(notice.text)
                    captureUndoButton
                }
                .lineLimit(1)
                .fixedSize()
                .transition(.opacity)
            } else {
                HStack(spacing: 6) {
                    // The ↵ fills once there's something to add.
                    NXCap("↵", height: 20, onInk: typed)
                        .background(typed ? NX.ink : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .animation(NXMotion.state(style), value: typed)
                    Text("add")
                }
                HStack(spacing: 6) {
                    NXCap("⇧↵", height: 20)
                    Text("add and open")
                }
            }
        }
        .font(.system(size: NXType.body))
        .foregroundStyle(NX.textSecondary)
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .overlay(alignment: .top) { Rectangle().fill(NX.border).frame(height: 1) }
        .padding(.horizontal, 10)
    }

    /// Whether the note line shows: opened, or holding a note.
    private var writesNote: Bool { draft.captureAssist.writesNote || !draft.captureNote.isEmpty }

    /// The note button and ⌥↩: opens the note line and gives it the
    /// keyboard, or gives the keyboard back to the title.
    private func toggleNote() {
        draft.captureAssist.writesNote = true
        draft.captureAssist.focusesNote.toggle()
    }

    // MARK: Voice

    private func toggleVoice() {
        voice?.toggle(for: draft, lists: library.lists, labels: library.labels, onSave: onVoiceSave)
    }

    private var voiceFailure: VoiceCaptureFailure? {
        if case let .failed(failure) = voice?.phase { failure } else { nil }
    }

    /// The tasks heard, each with what it saves and where it goes when that
    /// isn't the lit destination, and a way to leave one out.
    private var heard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !draft.captureText.isEmpty {
                Text("Your typed draft is kept. Add these tasks, then continue typing.")
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(draft.spokenTasks) { task in
                HStack(alignment: .top, spacing: 11) {
                    Circle()
                        .strokeBorder(NX.ink(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [2.6, 2.2]))
                        .frame(width: 17, height: 17)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(task.snapshot.title)
                            .font(.system(size: NXType.headline))
                            .foregroundStyle(NX.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        let chips = spokenChips(task)
                        if !chips.isEmpty {
                            NXFlow(spacing: 6) {
                                ForEach(chips) { NXChip(chip: $0, fresh: true) }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        draft.spokenTasks.removeAll { $0.id == task.id }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: NXType.micro, weight: .semibold))
                            .foregroundStyle(NX.ink(0.4))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(NXPressStyle())
                    .help("Leave Out")
                    .accessibilityLabel("Leave out “\(task.snapshot.title)”")
                }
                .accessibilityElement(children: .combine)
            }
            if voice?.usedIntelligence == true {
                Label("Read by Apple Intelligence", systemImage: "apple.intelligence")
                    .font(.system(size: NXType.caption, weight: .medium))
                    .foregroundStyle(NX.textQuaternary)
                    .padding(.leading, 28)
            }
        }
        .padding(EdgeInsets(top: 16, leading: 18, bottom: 14, trailing: 18))
    }

    /// A heard task's chips, as a typed task's, and its list's when it named
    /// one other than the lit destination.
    private func spokenChips(_ task: SpokenTask) -> [NXChipModel] {
        var chips = task.chips().map(model)
        if let list = task.listID.flatMap({ library.list($0) }), list.id != draft.captureListID {
            chips.insert(NXChipModel(id: "list", label: list.displayTitle, glyph: list), at: 0)
        }
        return chips
    }

    /// "Add to" and the lists wrap like the design's flex row, with the key
    /// hints on the trailing edge of the last line.
    private var destinations: some View {
        NXFlow(spacing: 6, alignment: .center, pinsLastToTrailing: true) {
            destinationChips
            hints
        }
        .padding(.horizontal, 14)
    }

    @ViewBuilder private var destinationChips: some View {
        Text("Add to")
            .font(.system(size: NXType.caption, weight: .medium))
            .foregroundStyle(NX.textTertiary)
            .padding(.trailing, 2)
            .frame(height: 23)
        // The list an @ token names is lit, as a pick is.
        let lit = draft.litCaptureDestinationID
        ForEach(library.lists) { list in
            destination(list, isOn: lit == list.id)
        }
    }

    /// The key hints, or for a moment what ⇧↩ just added.
    @ViewBuilder private var hints: some View {
        if let notice, !notice.failed {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: NXType.caption, weight: .semibold))
                Text(notice.text)
                captureUndoButton
            }
            .font(.system(size: NXType.caption, weight: .medium))
            .foregroundStyle(NX.greenText)
            .lineLimit(1)
            .fixedSize()
        } else {
            HStack(spacing: 6) {
                Text(hint)
                captureUndoButton
            }
                .font(.system(size: NXType.caption, weight: .medium))
                // The metadata ink, 4.5:1, so the keys read without leaning in.
                .foregroundStyle(NX.textTertiary)
                .fixedSize()
        }
    }

    @ViewBuilder private var captureUndoButton: some View {
        if let undoCapture {
            Button("Undo", action: undoCapture)
                .buttonStyle(NXPressStyle())
                .foregroundStyle(style.accentText)
                .help("Undo added tasks (⌘Z)")
                .accessibilityLabel("Undo added tasks")
                .accessibilityIdentifier("capture.undo")
        }
    }

    /// What Return and Escape do now, as each phase takes them.
    private var hint: String {
        if let voice, voice.isActive {
            switch voice.phase {
            case .listening: return "↩ done · esc cancel"
            case .understanding: return voice.canSkipReading ? "↩ skip" : ""
            default: return "esc cancel"
            }
        }
        let heard = draft.spokenTasks.count
        if heard > 0 { return "↩ add \(heard == 1 ? "task" : "\(heard) tasks") · esc close" }
        if draft.captureCompletion() != nil { return "↑↓ choose · ⇥ or ↩ complete · esc hide" }
        return voice == nil ? "⇥ destination · ↩ add · ⇧↩ add another" : "⇥ destination · ↩ add · ⌥⌘R speak"
    }

    /// Whether Settings reads dates from typed text, which the ghost and the
    /// field's hint promise only while it does.
    private var readsDates: Bool { draft.settings.parsesNaturalLanguageDates }

    /// The design's ghost, without its date while dates aren't read.
    private var example: String {
        if quick { return readsDates ? "Book this flight @Travel today" : "Book this flight @Travel" }
        return readsDates ? "Pay deposit friday 6pm #travel ~15m" : "Pay deposit #travel ~15m"
    }

    /// The typed text with its tokens tinted, plus the placeholder ghost.
    private func styled(_ parse: CaptureParse) -> some View {
        guard !parse.text.isEmpty else {
            return Text(example).foregroundStyle(NX.textQuaternary).textRenderer(NXTokenRenderer())
        }
        let text = parse.segments.reduce(Text(verbatim: "")) { text, segment in
            guard let kind = segment.kind else { return Text("\(text)\(Text(verbatim: segment.text).foregroundStyle(NX.ink))") }
            if quick {
                // MacCapture's tokens are semibold. The field typed into lies
                // under this copy, its caret placed by its own regular glyphs,
                // so each token keeps their width: its letters drawn semibold,
                // drawn a touch closer together.
                let wash = quickWash(kind, segment: segment.text)
                let token = Text(verbatim: segment.text).foregroundStyle(wash.text)
                    .fontWeight(.semibold)
                    .tracking(Self.semiboldTracking(segment.text, size: NXType.field))
                    .customAttribute(NXCaptureToken(segment: segment.id, tone: wash.text, wash: wash.fill))
                return Text("\(text)\(token)")
            }
            let tone = Self.tone(kind)
            let token = Text(verbatim: segment.text).foregroundStyle(tone)
                .customAttribute(NXCaptureToken(segment: segment.id, tone: tone))
            return Text("\(text)\(token)")
        }
        return text.textRenderer(NXTokenRenderer())
    }

    /// The tracking that draws `text` semibold as wide as it is regular, at
    /// `size` in the system font.
    static func semiboldTracking(_ text: String, size: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        func width(_ weight: NSFont.Weight) -> CGFloat {
            NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).size().width
        }
        return (width(.regular) - width(.semibold)) / CGFloat(text.count)
    }

    /// A typed token's colour, its chip's words, as the phone underlines what
    /// it read: a date or time in Today's gold, an estimate in Work's, a
    /// priority in the full ink (red is lateness alone); the rest in the
    /// ink's grey.
    static func tone(_ kind: CaptureParse.Kind) -> Color {
        switch kind {
        case .priority: NX.ink
        case .date, .time: NXPlaceColor.gold.text
        case .estimate: NXPlaceColor.amber.text
        default: NX.textSecondary
        }
    }

    /// Every token previews as soon as it's typed, from the same parse and
    /// draft Return saves, so the chips show what it will store, in the order
    /// the tokens were typed (`CaptureParse.chips`). Only a typed token's chip
    /// pops in; the Today and the label screen's label, which nothing typed
    /// brought, never pop.
    private func chips(_ parse: CaptureParse) -> [NXChipModel] {
        var chips = parse.chips(for: draft.capturePreview(parse), forToday: draft.captureForToday).map(model)
        // A label screen adds its own label, unless the text names it already.
        if let label = draft.captureLabelID.flatMap({ env.store.label(id: $0) }),
           !parse.labels.contains(label.name.lowercased()) {
            chips.append(NXChipModel(id: "screen-label", label: label.name, tone: .label(label.nxColor), pops: .never))
        }
        return chips
    }

    private func model(_ chip: CaptureChip) -> NXChipModel { .capture(chip, library: library) }

    private func destination(_ list: TaskList, isOn: Bool) -> some View {
        Button {
            draft.chooseCaptureDestination(list.id)
            refocus += 1
        } label: {
            HStack(spacing: 4) {
                // A symbol takes the chip's words on the chosen one's fill.
                NXListGlyph(list: list, size: 11, tint: isOn ? style.onAccent : nil)
                Text(list.displayTitle).font(.system(size: NXType.callout, weight: .medium)).lineLimit(1)
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 8)
            // The destination chosen is the accent's filled pill, as the
            // phone's capture sheet draws it; the others are wells.
            .foregroundStyle(isOn ? style.onAccent : NX.textSecondary)
            .background(isOn ? style.accent : NX.ink(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(NXPressStyle())
        .accessibilityLabel("Add to \(list.displayTitle)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        // The design's `background 140ms ease`.
        .animation(NX.ease(140), value: isOn)
    }
}

/// "From Safari  TAP Air Portugal · Amsterdam → Lisbon  ×": the page quick
/// capture attaches, which the task keeps as where it came from.
private struct NXCaptureAttachment: View {
    let source: TaskSource
    let detach: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "link").font(.system(size: NXType.callout, weight: .medium)).foregroundStyle(NX.textSecondary)
            Text("From \(source.appName ?? "the browser")").foregroundStyle(NX.textSecondary).fixedSize()
            Text(source.title ?? source.url?.host() ?? "")
                .fontWeight(.medium)
                .foregroundStyle(NX.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(source.url?.absoluteString ?? "")
            if let detach {
                Button(action: detach) {
                    Image(systemName: "xmark").font(.system(size: NXType.caption, weight: .semibold))
                }
                .buttonStyle(NXIconButtonStyle(size: 28, radius: 14, foreground: NX.textSecondary))
                .help("Don’t attach  ⌥")
                .accessibilityLabel("Don’t attach")
            }
        }
        .font(.system(size: NXType.body))
        .frame(height: 40)
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .background(NX.ink(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Attached from \(source.appName ?? "the browser"): \(source.title ?? source.url?.host() ?? "")")
    }
}

extension NXChipModel {
    /// A capture chip as the card draws it, from what the capture grammar
    /// read: its icon and tone, a label's own colour, and the words typed
    /// for it, which a click keeps as text.
    @MainActor
    static func capture(_ chip: CaptureChip, library: NextLibrary) -> NXChipModel {
        func labelColor(_ name: String) -> Color? {
            let name = name.drop { $0 == "#" }.lowercased()
            return library.labels.first { $0.name.lowercased() == name }?.nxColor
        }
        var model = switch chip.kind {
        case .day: NXChipModel(id: chip.id, label: chip.label, icon: "calendar", tone: .place(.gold), pops: chip.typed ? .withRow : .never)
        // A due time wears the clock, as a row's; the bell is a reminder's.
        case .time: NXChipModel(id: chip.id, label: chip.label, icon: "clock", tone: .place(.gold))
        case .repeatRule: NXChipModel(id: chip.id, label: chip.label, icon: "repeat", tone: .accent)
        case .label:
            // A label nobody has yet says Return makes it, so a slip of the
            // keys is seen before it's a label of its own.
            if let color = labelColor(chip.label) {
                NXChipModel(id: chip.id, label: chip.label, tone: .label(color))
            } else {
                NXChipModel(id: chip.id, label: "New #\(chip.label)", icon: "plus", tone: .neutral)
            }
        case let .priority(priority):
            NXChipModel(id: chip.id, label: chip.label, icon: "flag.fill", tone: priorityTone(priority),
                        fill: priority == .high)
        case .estimate: NXChipModel(id: chip.id, label: chip.label, icon: "timer", tone: .place(.amber))
        case .list:
            NXChipModel(id: chip.id, label: chip.label, glyph: library.lists.first { $0.displayTitle == chip.label })
        }
        model.raw = chip.raw
        return model
    }

    /// In the ink, with the rows' flag: High a step darker, never the
    /// lateness red.
    private static func priorityTone(_ priority: TaskPriority) -> NXTone {
        priority == .high ? .accent : .neutral
    }
}

/// A chip a typed token brought: a click keeps its words as text, in the
/// title, where they were read as a date, a label or a list by mistake.
private struct NXCaptureTokenChip: View {
    let chip: NXChipModel
    let keepAsText: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: keepAsText) {
            NXChip(chip: chip, fresh: chip.pops != .never)
                // Struck through on hover: what a click takes back.
                .overlay {
                    if hovering {
                        Rectangle().fill(NX.ink(0.45)).frame(height: 1).padding(.horizontal, 5)
                    }
                }
                .opacity(hovering ? 0.75 : 1)
        }
        .buttonStyle(NXPressStyle())
        .onHover { hovering = $0 }
        .help("Keep “\(chip.raw ?? chip.label)” as text")
        .accessibilityLabel(chip.label)
        .accessibilityHint("Keeps “\(chip.raw ?? chip.label)” as text in the title")
    }
}

/// The lists or labels the token being typed could be, under the field:
/// ↑ and ↓ move through them, Tab or Return takes one, as a click does.
private struct NXCaptureSuggestions: View {
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    let completion: CaptureCompletion
    let highlighted: CaptureCompletion.Option?
    let choose: (CaptureCompletion.Option) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(completion.options) { option in
                Button { choose(option) } label: { row(option, isOn: option == highlighted) }
                    .buttonStyle(NXPressStyle())
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(completion.kind == .list ? "Lists" : "Labels")
    }

    private func row(_ option: CaptureCompletion.Option, isOn: Bool) -> some View {
        HStack(spacing: 7) {
            if let list = library.list(option.listID) {
                NXListGlyph(list: list, size: 12).frame(width: 16)
            } else {
                Text("#").font(.system(size: NXType.callout, weight: .semibold)).foregroundStyle(NX.textTertiary).frame(width: 16)
            }
            Text(option.name).font(.system(size: NXType.body, weight: .medium)).foregroundStyle(NX.ink).lineLimit(1)
            Spacer(minLength: 8)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .background(isOn ? style.selectedFill : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((completion.kind == .list ? "List " : "Label ") + option.name)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// Voice capture at work on the capture card: a mic that swells with the
/// voice, the words heard so far (those still being made out paler), and
/// what it's doing, with its stop button.
private struct NXVoicePanel: View {
    @Environment(\.nextStyle) private var style
    let voice: VoiceCapture
    let stop: () -> Void

    var body: some View {
        let listener = voice.listener
        HStack(alignment: .top, spacing: 11) {
            ZStack {
                Circle()
                    .fill(style.accentMark.opacity(0.16))
                    .frame(width: 17 + 12 * listener.level, height: 17 + 12 * listener.level)
                Image(systemName: "mic.fill")
                    .font(.system(size: NXType.micro, weight: .semibold))
                    .foregroundStyle(style.accentMark)
            }
            .frame(width: 17, height: 17)
            .padding(.top, 3)
            .animation(.linear(duration: 0.08), value: listener.level)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                words(listener)
                    .font(.system(size: NXType.headline))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                status
                    .font(.system(size: NXType.caption, weight: .medium))
                    .foregroundStyle(NX.textTertiary)
                if let note = voice.intelligence.note {
                    Text(note)
                        .font(.system(size: NXType.caption))
                        .foregroundStyle(NX.textQuaternary)
                }
            }

            // Done while listening; while what was said is read, Skip takes
            // it the plain way at once, as Return and Escape do.
            let reading = voice.phase == .understanding
            Button(action: stop) {
                Image(systemName: voice.phase == .listening ? "stop.circle.fill" : reading ? "forward.end.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: NXType.title))
                    .foregroundStyle(voice.phase == .listening ? style.accent : NX.ink(0.3))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NXPressStyle())
            .disabled(reading && !voice.canSkipReading)
            .help(voice.phase == .listening ? "Done (↩)" : reading ? "Skip Apple Intelligence" : "Stop")
            .accessibilityLabel(voice.phase == .listening ? "Done speaking" : reading ? "Skip Apple Intelligence" : "Stop")
        }
        .padding(EdgeInsets(top: 16, leading: 18, bottom: 14, trailing: 18))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Voice capture")
    }

    private func words(_ listener: VoiceListener) -> Text {
        guard !listener.transcript.isEmpty else {
            return Text(voice.phase == .listening ? "Say a task, or several…" : "")
                .foregroundStyle(NX.textQuaternary)
        }
        let settled = Text(verbatim: listener.confirmed).foregroundStyle(voice.phase == .understanding ? NX.textTertiary : NX.ink)
        let guess = Text(verbatim: listener.tentative).foregroundStyle(NX.textQuaternary)
        return Text("\(settled)\(guess)")
    }

    @ViewBuilder private var status: some View {
        switch voice.phase {
        case .preparing(nil):
            Text("Getting ready…")
        case let .preparing(progress?):
            Text("Downloading speech recognition · \(Int(progress * 100))%")
        case .understanding:
            if voice.intelligence == .available {
                Label("Reading with Apple Intelligence…", systemImage: "apple.intelligence")
            } else {
                Text("Reading…")
            }
        default:
            Text("Listening · pause when you’re done")
        }
    }
}

extension VoiceCapture {
    /// Return or Escape while Apple Intelligence reads what was said, in the
    /// window's capture or Quick Add's: the words are taken the plain way at
    /// once and wait for review, as the card's Skip takes them.
    func skipReadingForReview() {
        guard canSkipReading else { return }
        preserveForReview()
        skipReading()
    }
}

/// Why voice capture didn't listen, with the way to let it where there is one.
private struct NXVoiceFailureLine: View {
    let failure: VoiceCaptureFailure

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "mic.slash.fill").font(.system(size: NXType.caption, weight: .semibold))
            Text(failure.message).fixedSize(horizontal: false, vertical: true)
            if failure == .microphoneDenied,
               let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                Button("Open Settings") { NSWorkspace.shared.open(settings) }
                    .buttonStyle(.link)
            }
        }
        .font(.system(size: NXType.caption, weight: .medium))
        .foregroundStyle(failure == .nothingHeard ? NX.textTertiary : NX.redText)
    }
}

/// Marks a capture token's runs so `NXTokenRenderer` can draw its chip. The
/// segment tells one token from the next, since a token set in more than one
/// font (a fallback for another script, say) arrives as several runs.
struct NXCaptureToken: TextAttribute {
    let segment: Int
    let tone: Color
    /// Quick capture's token: a rounded wash behind it, with no rule.
    var wash: Color? = nil
    /// A new task's token (MacNewTask): a 1.5pt dotted rule under it, and
    /// `wash` only while it's `fresh`, fading as the renderer's `washLevel` does.
    var dotted = false
    var fresh = false
}

/// Draws each token on a softly rounded tint with a 1.5pt rule along the
/// inside of its bottom edge, behind the unchanged glyphs, so the tinted
/// text still lines up with the field typed into underneath.
struct NXTokenRenderer: TextRenderer {
    /// How much of a fresh dotted token's wash shows: 1 as it's read, then
    /// fading to none.
    var washLevel: Double = 0

    var animatableData: Double {
        get { washLevel }
        set { washLevel = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            // One chip per token, across all of its runs.
            var chips: [(token: NXCaptureToken, bounds: CGRect)] = []
            for run in line {
                guard let token = run[NXCaptureToken.self] else { continue }
                let bounds = run.typographicBounds.rect
                if let last = chips.last, last.token.segment == token.segment {
                    chips[chips.count - 1].bounds = last.bounds.union(bounds)
                } else {
                    chips.append((token, bounds))
                }
            }
            for (token, bounds) in chips {
                if token.dotted {
                    // MacNewTask's `border-bottom:1.5px dotted`, under the glyphs' box.
                    if token.fresh, washLevel > 0, let wash = token.wash {
                        context.fill(Path(roundedRect: bounds.insetBy(dx: -3, dy: -1), cornerRadius: 6, style: .continuous),
                                     with: .color(wash.opacity(washLevel)))
                    }
                    var rule = Path()
                    rule.move(to: CGPoint(x: bounds.minX + 0.75, y: bounds.maxY + 0.75))
                    rule.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY + 0.75))
                    context.stroke(rule, with: .color(token.tone),
                                   style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0, 3]))
                    continue
                }
                if let wash = token.wash {
                    // MacCapture's `padding:2px 8px;border-radius:8px`, reaching into
                    // the spaces either side (a space at 20pt is about 5pt) while
                    // two tokens a space apart stay apart, so the glyphs stay over
                    // the field's.
                    let rect = bounds.insetBy(dx: -2, dy: -2)
                    context.fill(Path(roundedRect: rect, cornerRadius: 8, style: .continuous), with: .color(wash))
                    continue
                }
                let chip = Path(roundedRect: bounds, cornerRadius: 5, style: .continuous)
                context.fill(chip, with: .color(token.tone.opacity(0.1)))
                var rule = context
                rule.clip(to: chip)
                rule.fill(Path(CGRect(x: bounds.minX, y: bounds.maxY - 1.5, width: bounds.width, height: 1.5)),
                          with: .color(token.tone.opacity(0.33)))
            }
            for run in line { context.draw(run) }
        }
    }
}

// MARK: - Search

/// The app's search (tasks, notes, headings, list titles and summaries,
/// archived lists, diacritic-insensitive) in the Next overlay.
enum NXSearch {
    /// Results listed at once, as the design's; typing more narrows them.
    static let shownLimit = 12

    @MainActor
    static func options(_ workbench: Workbench) -> SearchOptions {
        var options = SearchOptions()
        options.query = workbench.searchQuery
        options.includesCompleted = workbench.searchIncludesCompleted
        return options
    }

    /// The listed results. The last answer stays listed while the query typed
    /// since is searched, so the list narrows rather than blanking; an empty
    /// field lists nothing, even before the session hears of it.
    @MainActor
    static func hits(_ session: SearchSession, workbench: Workbench) -> [SearchHit] {
        guard !options(workbench).needle.isEmpty else { return [] }
        return Array(session.hits.prefix(shownLimit))
    }

    /// Whether the results for the query typed now are still to come; the
    /// listed ones answer an older query.
    @MainActor
    static func isAnswering(_ session: SearchSession, workbench: Workbench) -> Bool {
        let options = options(workbench)
        return !options.needle.isEmpty && (session.isSearching || session.hitsOptions != options)
    }

    /// Whether Return waits for the answer to open its first result. Typing
    /// puts the choice back on the first row, so a choice further down was
    /// made among the listed rows, and it opens as they are.
    @MainActor
    static func waitsForAnswer(_ session: SearchSession, workbench: Workbench) -> Bool {
        workbench.searchIndex == 0 && isAnswering(session, workbench: workbench)
    }

    /// Tasks open in the inspector on their Next screen and lists on theirs.
    /// Notes, headings, summaries and archived content are revealed in the
    /// list's document, as the app's search always has, for the visit only:
    /// the list's saved presentation stays (`Navigator.reveal`). A listed
    /// result opens with the query it was found for, even while a newer one
    /// is searched.
    @MainActor
    static func open(_ hit: SearchHit, env: AppEnvironment, library: NextLibrary, overlays: NXOverlayState) {
        let workbench = env.workbench
        let request: ContentReveal
        do {
            let context = env.store.context
            request = try ContentReveal.resolve(hit.id, field: hit.field, query: overlays.search.hitsOptions.needle,
                                                blocks: context.fetch(FetchDescriptor<Block>()),
                                                lists: context.fetch(FetchDescriptor<TaskList>()))
        } catch {
            overlays.searchUnavailable = error.localizedDescription
            return
        }
        overlays.willNavigate()
        env.navigator.isSearchOpen = false
        let list = request.isArchived ? nil : library.list(request.listID)
        if let list, request.destination == .list(list.id), request.field == .text {
            workbench.go(workbench.route(for: list))
        } else if let list, let taskID = request.taskID, request.blockID == taskID {
            workbench.go(workbench.route(for: list))
            // Once the new screen is up, so it scrolls to the row.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { workbench.inspect(taskID) }
        } else {
            env.navigator.reveal(request)
        }
    }
}

/// Feeds the search session the library, rebuilt only when records change,
/// not on every keystroke.
struct NXSearchCorpus: View {
    let session: SearchSession
    @Query private var blocks: [Block]
    @Query private var lists: [TaskList]

    var body: some View {
        let corpus = SearchCorpus(blocks: blocks, lists: lists)
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: corpus, initial: true) { _, updated in session.update(corpus: updated) }
            .accessibilityHidden(true)
    }
}

struct NXSearchRow: View {
    @Environment(\.nextStyle) private var style
    let hit: SearchHit
    let needle: String
    let isOn: Bool

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: hit.symbol)
                .font(.system(size: NXType.body))
                .foregroundStyle(isOn ? NX.ink(0.6) : NX.ink(0.4))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(highlighted(hit.title))
                    .font(.system(size: NXType.body, weight: .medium))
                    .foregroundStyle(NX.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !hit.snippet.isEmpty {
                    Text(highlighted(hit.snippet))
                        .font(.system(size: NXType.callout))
                        .foregroundStyle(NX.textSecondary)
                        .lineLimit(2)
                }
                context
                    .font(.system(size: NXType.caption, weight: .medium))
                    .foregroundStyle(NX.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 10)
        .background(isOn ? style.selectedFill : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        // One result, which Return opens while it's highlighted.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(hit))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    /// The title, the matched passage and where it is, as VoiceOver reads them.
    static func spoken(_ hit: SearchHit) -> String {
        let context = hit.context + (hit.dueDate.map { ", " + NXFormat.dueLabel($0) } ?? "")
            + (hit.field == .note ? ", matched in note" : "")
        return [hit.title, hit.snippet, context].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Where the hit is, after its list's icon, as the design's `emoji + " " + name`,
    /// then its due day, and "matched in note" when only its note matched.
    private var context: Text {
        let text = hit.context + (hit.dueDate.map { " · " + NXFormat.dueLabel($0) } ?? "")
            + (hit.field == .note ? " · matched in note" : "")
        guard let icon = hit.listIcon else { return Text(verbatim: text) }
        return Text("\(NXListGlyph.text(icon, size: 11)) \(text)")
    }

    /// Tints the match with the same folding the search used.
    private func highlighted(_ text: String) -> AttributedString {
        var value = AttributedString(text)
        if !needle.isEmpty,
           let range = value.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) {
            // The ink on the match's honey, which stands off the card and
            // the row on show alike, in either appearance.
            value[range].backgroundColor = NX.matchWash
            value[range].foregroundColor = NX.ink
        }
        return value
    }
}

/// Up to ten whole rows, scrolling only when they overflow, the last one
/// fading into the card's edge while more wait below it rather than cut
/// through the middle.
private struct NXOverlayList<Content: View>: View {
    @ViewBuilder var content: () -> Content
    /// Rows wait below the last one on show.
    @State private var moreBelow = false

    /// Ten 34 pt rows, the 1 pt between them and the list's 6 pt above.
    private static var maxHeight: CGFloat { 6 + 10 * 34 + 9 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                content()
            }
            .padding(6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.containerSize.height < geometry.contentSize.height - 2
        } action: { _, more in moreBelow = more }
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .black.opacity(moreBelow ? 0.15 : 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 22)
            }
        }
        .frame(maxHeight: Self.maxHeight)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Palette

struct NXCommand: Identifiable {
    var id: String
    var icon: String
    var label: String
    var key = ""
    var tone: Color?
    var needsTarget = false
    /// Changes a date, so it's offered only while a target can have one
    /// (`Workbench.canSchedule`): not for done tasks alone.
    var schedules = false
    /// Leaves the current screen or task, so focus isn't handed back to it.
    var navigates = false
    var run: @MainActor () -> Void
}

enum NXPalette {
    /// Whether ⌘K lists `command`: one acting on tasks only with a target,
    /// one changing a date only while a target can have one, and only those
    /// whose words hold the query.
    static func offers(_ command: NXCommand, hasTarget: Bool, canSchedule: Bool, query: String) -> Bool {
        (!command.needsTarget || hasTarget) && (!command.schedules || canSchedule)
            && (query.isEmpty || command.label.lowercased().contains(query))
    }

    /// The commands the query matches, those that act on tasks only while
    /// one is focused or selected, unless `anyTarget` asks what would match
    /// with one.
    @MainActor
    static func commands(env: AppEnvironment, library: NextLibrary, anyTarget: Bool = false) -> [NXCommand] {
        let workbench = env.workbench
        let hasTarget = anyTarget || !workbench.targetTasks.isEmpty
        let canSchedule = anyTarget || workbench.canSchedule(workbench.targetTasks)
        let query = workbench.paletteQuery.trimmingCharacters(in: .whitespaces).lowercased()
        func act(_ body: @escaping @MainActor ([UUID]) -> Void) -> @MainActor () -> Void {
            {
                let ids = workbench.targetTasks.map(\.id)
                if !ids.isEmpty { body(ids) }
            }
        }
        let nav: [(AppRoute, String, String, String)] = [
            (.today, "sun.max", "Go to Today", "G T"),
            (.inbox, "tray", "Go to Inbox", "G I"),
            (.lists, "square.2.layers.3d", "Go to Lists", "G L"),
            (.work, "timer", "Go to Work", "G W"),
            (.calendar, "calendar", "Go to Calendar", "G C"),
            (.tasks, "checklist", "Go to Tasks", "G A"),
            (.activity, "square.grid.2x2", "Go to Activity", "G H"),
            (.trash, "trash", "Go to Trash", ""),
            (.settings, "gearshape", "Open Settings", "⌘,"),
        ]
        // Commands, so titled as the menu bar titles the same ones, word for
        // word where it has them (Writing › Build language patterns).
        var all: [NXCommand] = [
            NXCommand(id: "done", icon: "checkmark.circle", label: "Mark as Done", key: "E", needsTarget: true,
                      run: act { workbench.complete($0) }),
            NXCommand(id: "today", icon: "calendar", label: "Due Today", key: "T", needsTarget: true, schedules: true,
                      run: act { workbench.schedule($0, offset: 0) }),
            NXCommand(id: "tomorrow", icon: "sun.horizon", label: "Due Tomorrow", key: "M", needsTarget: true,
                      schedules: true, run: act { workbench.schedule($0, offset: 1) }),
            NXCommand(id: "plan", icon: "calendar.badge.clock", label: "Plan for Today", key: "P", needsTarget: true,
                      run: act { workbench.plan($0) }),
            NXCommand(id: "fit", icon: "sparkles", label: "Find a Slot", needsTarget: true,
                      run: act { workbench.fit($0) }),
            NXCommand(id: "work", icon: "play.fill", label: "Start Working", needsTarget: true,
                      run: act { workbench.startWork($0[0]) }),
            NXCommand(id: "star", icon: "flag", label: "Flag", key: "F", needsTarget: true,
                      run: act { workbench.star($0) }),
        ]
        // Snooze is the Inbox's: elsewhere a task's day or plan says when it's for.
        if env.navigator.route == .inbox {
            all += [
                NXCommand(id: "snooze", icon: "moon.zzz", label: "Snooze Until Tomorrow", key: "S", needsTarget: true,
                          run: act { workbench.snooze($0, until: Workbench.snoozeDays()[0].day) }),
                NXCommand(id: "snooze-week", icon: "moon.zzz", label: "Snooze Until Next Week", key: "⇧S", needsTarget: true,
                          run: act { workbench.snooze($0, until: Workbench.snoozeDays()[2].day) }),
            ]
        }
        all += library.lists.map { list in
            NXCommand(id: "move-\(list.id)", icon: "arrow.turn.down.right", label: "Move to \(list.displayTitle)", needsTarget: true,
                      run: act { workbench.move($0, to: list.id) })
        }
        all += [
            NXCommand(id: "details", icon: "sidebar.right", label: "Open Details", key: "↩", needsTarget: true, navigates: true,
                      run: act { workbench.inspect($0[0]) }),
            NXCommand(id: "page", icon: workbench.isTaskPageOpen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                      label: workbench.isTaskPageOpen ? "Collapse Details" : "Expand Details", key: "⇧⌘↩",
                      needsTarget: true, navigates: true,
                      run: act { ids in
                          if !workbench.isTaskPageOpen, env.navigator.openTaskID != ids[0] { workbench.inspect(ids[0]) }
                          workbench.toggleTaskPage()
                      }),
            NXCommand(id: "date", icon: "calendar", label: "Change Date…", key: "D", needsTarget: true, schedules: true,
                      run: act { ids in
                          let anchor = workbench.focusID.flatMap { ids.contains($0) ? $0 : nil } ?? ids[0]
                          workbench.openDatePanel(ids, anchor: NXDatePanelAnchor.row(anchor), byKey: true)
                      }),
            NXCommand(id: "trash", icon: "trash", label: "Move to Trash", key: "⌫", tone: NX.redText, needsTarget: true,
                      navigates: true, run: act { workbench.trash($0) }),
            NXCommand(id: "new", icon: "plus.circle", label: "New Task…", key: "N") { workbench.openCapture() },
            NXCommand(id: "search", icon: "magnifyingglass", label: "Search", key: "/") { env.navigator.isSearchOpen = true },
            NXCommand(id: "undo", icon: "arrow.uturn.backward", label: "Undo Last Change", key: "⌘Z") { workbench.undoLast() },
            // A window of its own beside this one, so focus stays where it was.
            NXCommand(id: "shortcuts", icon: "keyboard", label: "Show Keyboard Shortcuts", key: "⌘/") {
                env.showShortcuts()
            },
        ]
        all += nav.map { route, icon, label, key in
            NXCommand(id: "go-\(label)", icon: icon, label: label, key: key, navigates: true) { workbench.go(route) }
        }
        all += library.destinations.map { list in
            NXCommand(id: "open-\(list.id)", icon: "square.2.layers.3d", label: "Open \(list.displayTitle)", navigates: true) {
                workbench.go(.list(list.id))
            }
        }
        // And each label's page, as each list's.
        all += library.labels.map { label in
            NXCommand(id: "open-label-\(label.id)", icon: "tag", label: "Open #\(label.name)", navigates: true) {
                workbench.go(.label(label.id))
            }
        }
        // A section's name and its removal, which the sidebar offers only on a right-click.
        for section in library.sections {
            let name = NXFormat.quoted(section.displayTitle)
            all.append(NXCommand(id: "rename-section-\(section.id)", icon: "pencil", label: "Rename Section \(name)…",
                                 navigates: true) { workbench.renameSectionInSidebar(section.id) })
            if !section.isDefault {
                all.append(NXCommand(id: "delete-section-\(section.id)", icon: "folder.badge.minus", label: "Delete Section \(name)",
                                     tone: NX.redText) { workbench.deleteSection(section) })
            }
        }
        let filtered = all.enumerated().filter { _, command in
            offers(command, hasTarget: hasTarget, canSchedule: canSchedule, query: query)
        }
        guard !query.isEmpty else { return filtered.map(\.element) }
        return filtered.sorted { a, b in
            let x = a.element.label.lowercased().range(of: query).map { a.element.label.lowercased().distance(from: a.element.label.lowercased().startIndex, to: $0.lowerBound) } ?? 0
            let y = b.element.label.lowercased().range(of: query).map { b.element.label.lowercased().distance(from: b.element.label.lowercased().startIndex, to: $0.lowerBound) } ?? 0
            return x == y ? a.offset < b.offset : x < y
        }.map(\.element)
    }

    /// Closes the palette, then runs the command once the card is gone.
    @MainActor
    static func run(_ command: NXCommand, env: AppEnvironment, overlays: NXOverlayState) {
        if command.navigates { overlays.willNavigate() }
        env.navigator.isCommandPaletteOpen = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { command.run() }
    }
}

private struct NXPaletteCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let overlays: NXOverlayState
    /// The command the pointer just moved the highlight to.
    @State private var pointedID: String?

    var body: some View {
        @Bindable var workbench = env.workbench
        let commands = NXPalette.commands(env: env, library: library)
        let index = min(workbench.paletteIndex, max(0, commands.count - 1))
        let targets = workbench.targetTasks
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "bolt").font(.system(size: NXType.headline)).foregroundStyle(NX.ink(0.4))
                TextField("Type an action or a place…", text: $workbench.paletteQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: NXType.headline))
                    .foregroundStyle(NX.ink)
                    .modifier(NXAutofocus())
                    .onChange(of: workbench.paletteQuery) { _, _ in workbench.paletteIndex = 0 }
                Text(targets.isEmpty ? "No task focused"
                     : targets.count == 1 ? NXFormat.short(targets[0].displayTitle) : "\(targets.count) selected")
                    .font(.system(size: NXType.caption, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(NX.textTertiary)
                    .padding(.vertical, 5)
                    .padding(.horizontal, 8)
                    .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .frame(maxWidth: 200, alignment: .trailing)
                    .fixedSize()
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .overlay(alignment: .bottom) { NXHairline(NX.border) }

            NXOverlayList {
                ForEach(Array(commands.enumerated()), id: \.element.id) { offset, command in
                    NXPaletteRow(command: command, isOn: offset == index)
                        .onHover { inside in
                            guard inside, offset != index else { return }
                            pointedID = command.id
                            workbench.paletteIndex = offset
                        }
                        .onTapGesture { NXPalette.run(command, env: env, overlays: overlays) }
                        .accessibilityAction { NXPalette.run(command, env: env, overlays: overlays) }
                }
                if commands.isEmpty {
                    // Task actions only list with a task to act on: when one
                    // of them is what the query names, say so rather than
                    // show an empty card.
                    let needsTask = targets.isEmpty && !NXPalette.commands(env: env, library: library, anyTarget: true).isEmpty
                    Text(needsTask ? "“\(NXFormat.short(workbench.paletteQuery))” acts on a task. Focus or select one first."
                         : "No actions match “\(NXFormat.short(workbench.paletteQuery))”.")
                        .font(.system(size: NXType.body))
                        .foregroundStyle(NX.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
            }
            .modifier(NXScrollToIndex(ids: commands.map(\.id), index: index))
        }
        .frame(maxWidth: 560)
        .modifier(NXAnnounceHighlight(id: commands.indices.contains(index) ? commands[index].id : nil,
                                      spoken: commands.indices.contains(index) ? commands[index].label : nil,
                                      pointed: $pointedID))
    }
}

/// Tells VoiceOver which row Return now runs, from the field: after ↑ or ↓,
/// or when typing brings a new row to the top. A row the pointer highlighted
/// isn't read out, as the pointer following VoiceOver's cursor would have it
/// spoken twice.
private struct NXAnnounceHighlight<ID: Hashable>: ViewModifier {
    let id: ID?
    let spoken: String?
    @Binding var pointed: ID?

    func body(content: Content) -> some View {
        content.onChange(of: id) { _, id in
            let byPointer = id != nil && id == pointed
            pointed = nil
            guard !byPointer, id != nil, let spoken else { return }
            AccessibilityNotification.Announcement(spoken).post()
        }
    }
}

/// Keeps the chosen row visible as arrows move through the palette or results.
private struct NXScrollToIndex<ID: Hashable>: ViewModifier {
    let ids: [ID]
    let index: Int

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: index) { _, index in
                guard ids.indices.contains(index) else { return }
                proxy.scrollTo(ids[index])
            }
        }
    }
}

private struct NXPaletteRow: View {
    @Environment(\.nextStyle) private var style
    let command: NXCommand
    let isOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: command.icon)
                .font(.system(size: NXType.body))
                .foregroundStyle(command.tone ?? NX.ink(0.5))
                .frame(width: 16)
            Text(command.label).font(.system(size: NXType.body, weight: .medium)).lineLimit(1)
            Spacer(minLength: 8)
            // As a menu's shortcut: keycaps in the secondary ink, readable at a glance.
            if !command.key.isEmpty { NXKeycap(command.key) }
        }
        .frame(minHeight: 16)
        .foregroundStyle(NX.ink)
        .padding(.vertical, 9)
        .padding(.horizontal, 10)
        .background(isOn ? style.selectedFill : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        // One command, which Return runs while it's highlighted.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(command.label)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .id(command.id)
    }
}
