//
//  NextToolbar.swift
//  openlist
//

import SwiftUI

/// The 52pt bar over the main pane: crumb, undo, Actions and New Task. It
/// also presents the Work panel, whatever opens it: the Work menu or a
/// notification. Work under way shows where the 2030 design puts it: Today's
/// Up next, the Calendar's card, Focus and its menu-bar clock.
struct NextToolbar: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    @Environment(\.nxTrafficLightsInset) private var trafficLightsInset
    let crumb: String
    /// Over Today, which draws its own title and floating toolbar: no crumb,
    /// buttons or rule, only Show Sidebar and the drag strip.
    var bare = false

    private var workbench: Workbench { env.workbench }


    var body: some View {
        @Bindable var calendar = env.calendar
        // The sidebar is the way back, as the 2030 pages draw no Back; ⌘[
        // still goes back anywhere.
        let drilled = workbench.isTaskPageOpen || env.navigator.route.isDrilledIn
        // The page's large title says where you are; the crumb repeats it only
        // once it scrolls away, or to show the path to a page drilled into.
        let showsCrumb = !bare && (drilled || workbench.pageTitleScrolledAway)
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                // With the sidebar hidden, the way to show it again by pointer.
                if !workbench.showsSidebar {
                    Button { workbench.toggleSidebar() } label: {
                        Image(systemName: "sidebar.left").font(.system(size: NXType.body, weight: .medium))
                            .frame(width: 17, height: 17)
                    }
                    .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.06), radius: 6,
                                                    padding: EdgeInsets(top: 3, leading: 3, bottom: 3, trailing: 3),
                                                    foreground: NX.ink(0.6)))
                    .help("Show Sidebar (⌘\\)")
                    .accessibilityLabel("Show Sidebar")
                }
                // It keeps its first 80 pt however narrow the bar.
                NXWidthFloor(showsCrumb ? 80 : 0) {
                    Text(crumb)
                        .font(.system(size: NXType.callout, weight: .medium))
                        .foregroundStyle(NX.textTertiary)
                        .lineLimit(1)
                }
                .opacity(showsCrumb ? 1 : 0)
                .animation(NX.ease(160), value: showsCrumb)
                // The window's title says it all the same, for VoiceOver.
                .accessibilityHidden(!showsCrumb)
            }

            Spacer(minLength: 8)

            if !bare { HStack(spacing: 6) {
                // Every button here is a symbol alone, named under the pointer
                // and to VoiceOver; New Task's + is the one in a pill.
                if let undo = workbench.undoLabel {
                    undoButton(undo)
                        // The design's fadeIn, 200ms ease, as it shows; it goes at
                        // once, and its name changes in place.
                        .transition(.asymmetric(insertion: .opacity.animation(NX.ease(200)), removal: .identity))
                }
                toolButton(icon: "bolt", help: "Actions (⇧⌘K)") { env.navigator.isCommandPaletteOpen.toggle() }
                .fixedSize()
                .accessibilityLabel("Actions")

                Button { workbench.openCapture() } label: {
                    Image(systemName: "plus").font(.system(size: NXType.caption, weight: .bold))
                        .frame(height: NX.lineHeight(NXType.callout))
                }
                // A soft ink pill, not the filled accent: it's there on every
                // screen, so a filled one would compete with each one's own
                // primary action. It deepens under the pointer. The same +
                // on every page.
                .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.1), rest: NX.ink(0.06), radius: 8,
                                                padding: EdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10),
                                                foreground: NX.ink, hoverForeground: NX.ink))
                .fixedSize()
                .help("New Task (N)")
                .accessibilityLabel("New Task")

                // Named as File ▸ New Tasks by Voice…, which it does.
                toolButton(icon: "mic", help: "New Tasks by Voice (⌥⌘R)") { workbench.openCapture(listens: true) }
                .fixedSize()
                .accessibilityLabel("New Tasks by Voice")
                .accessibilityHint("Opens voice capture and starts listening.")
                .accessibilityIdentifier("toolbar.voice")
            }
            // The buttons keep their room; the crumb truncates first, down to its floor.
            .layoutPriority(1)
            }
        }
        .padding(.leading, 18 + trafficLightsInset)
        .padding(.trailing, 18)
        .frame(height: 52)
        .background(alignment: .top) {
            // Over Today the strip is the bar's top 38pt, above the page's
            // floating toolbar, so the window drags from its top with the
            // sidebar hidden too.
            Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture())
                .frame(height: bare ? 38 : nil)
        }
        .overlay(alignment: .bottom) { if !bare { NXHairline(NX.border) } }
        // The panel's arrow points at the bar's middle.
        .popover(isPresented: $calendar.isWorkPanelPresented, attachmentAnchor: .point(.bottom), arrowEdge: .bottom) {
            WorkPopover().environment(env).environment(\.nextStyle, style)
        }
        // Asked for as the window opened, as Work ▸ Show Work does with it
        // closed, the panel shows once the bar it hangs from is up. Any other
        // ask with no window to show it in, as a notification's Start makes,
        // has lapsed: the window doesn't open onto it hours later.
        .onAppear {
            let asked = env.showsWorkPanelOnOpen
            env.showsWorkPanelOnOpen = false
            guard calendar.isWorkPanelPresented else { return }
            calendar.isWorkPanelPresented = false
            if asked { DispatchQueue.main.async { calendar.isWorkPanelPresented = true } }
        }
        .onChange(of: recordingAnnouncement) { _, announcement in
            guard let announcement else { return }
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: announcement, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
        .zIndex(40)
    }

    /// Only meaningful transitions announce; timer ticks and suggestions do not.
    private var recordingAnnouncement: String? {
        let calendar = env.calendar
        if let notice = calendar.notice { return notice }
        if let conflict = calendar.workConflict, let session = calendar.activeSession, session.occurrenceID == conflict.occurrenceID {
            return "Still recording. \(session.title) is running into \(workbench.conflictLabel(conflict, inSentence: true))."
        }
        if let session = calendar.activeSession { return "Recording work on \(session.title)." }
        if let summary = calendar.workCompletion { return "Completed \(summary.title). Recording stopped." }
        if let task = calendar.resumableTask { return "Paused \(task.displayTitle). No time is being recorded." }
        return nil
    }

    /// Undo, named after the latest change under the pointer.
    private func undoButton(_ undo: String) -> some View {
        toolButton(icon: "arrow.uturn.backward", help: "Undo \(undo) (⌘Z)") { workbench.undoLast() }
        .fixedSize()
        .accessibilityLabel("Undo \(undo)")
    }

    private func toolButton(icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: NXType.body, weight: .medium))
        }
        .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.06), radius: 8,
                                        padding: EdgeInsets(top: 5, leading: 9, bottom: 5, trailing: 9)))
        .help(help)
    }
}

/// Keeps at least `floor` of the content's width, or all of it when narrower,
/// however little the bar offers, so the crumb shows a word or two however
/// many buttons the bar holds.
private struct NXWidthFloor: Layout {
    let floor: CGFloat
    init(_ floor: CGFloat) { self.floor = floor }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let ideal = content.sizeThatFits(.unspecified).width
        let width = max(proposal.width ?? ideal, min(ideal, floor))
        return content.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

extension AppRoute {
    /// A page reached through another rather than from the sidebar's
    /// destinations: a list, or a label.
    var isDrilledIn: Bool {
        switch self {
        case .list, .label: true
        default: false
        }
    }
}
