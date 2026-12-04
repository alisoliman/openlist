//
//  InboxTriagePane.swift
//  OpenlistiOS
//

import SwiftUI

/// The Inbox's right-hand column on a wide window: the picked capture's
/// triage card, the same card, choices and decisions Triage deals
/// (`TriageCard`, `TriageDecisions`), standing in the middle of the column
/// with the decisions one cluster right under the choices. Each decision is
/// made on the Inbox's own pass, so the hero's count, Undo and a later
/// Triage agree with it, and `decided` hears of it first, so the rows can
/// move on to the next. With nothing left to triage, the finished pass
/// stands there instead: what each decision took, and the way to go over
/// what was skipped.
struct InboxTriagePane: View {
    /// The capture whose card is on show; nil once none is left to triage.
    let card: Block?
    /// What's still to triage, for the finished pass's tally.
    let queue: [Block]
    /// Told before each decision, with the card it's made on.
    let decided: (Block) -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @State private var draft = TriageDraft()
    @State private var picksDate = false
    @State private var picksList = false
    @State private var picksSnooze = false
    /// The column's height, which the card and its decisions centre in.
    @State private var height: CGFloat = 0

    /// The least the card is composed for: its chips' card a phone's width.
    static let minWidth: CGFloat = 400

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let card {
                    // The card leaving and the one coming in share the spot.
                    ZStack(alignment: .top) {
                        TriageCard(task: card, now: env.now, draft: $draft, picksDate: $picksDate, picksList: $picksList)
                            .id(card.id)
                            .transition(style.reduceMotion ? .opacity
                                        : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                      removal: .opacity))
                    }
                    TriageDecisions(task: card, mode: .inbox, draft: draft, picksSnooze: $picksSnooze,
                                    clustered: true, deciding: decided)
                        .padding(.top, TriageScreen.handGap)
                } else {
                    finished
                }
            }
            .foregroundStyle(OL.ink)
            .padding(.horizontal, OLMetrics.gutter)
            .frame(maxWidth: TriageScreen.columnWidth)
            // A little above the middle, by the tray's place under the
            // decisions, which answers each with Undo and mustn't cover them.
            .padding(.bottom, TriageScreen.trayRoom - OLMetrics.screenBottom)
            .padding(.vertical, OLMetrics.screenBottom)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        // The column's height without the keyboard, which an edited title
        // brings up: the card stays where it was.
        .background {
            Color.clear
                .ignoresSafeArea(.keyboard)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
                .accessibilityHidden(true)
        }
        .background(OLSurfaceMode.utility.page.ignoresSafeArea())
        .environment(\.olSurfaceMode, .utility)
        .animation(style.fading(.snappy(duration: 0.3)), value: card?.id)
        .animation(style.fading(.snappy(duration: 0.2)), value: draft)
        .onChange(of: card?.id) { draft = TriageDraft() }
        .modifier(TriageSheets(card: card, mode: .inbox, draft: $draft, picksDate: $picksDate, picksList: $picksList,
                               picksSnooze: $picksSnooze, deciding: decided))
    }

    /// The pass done: what each decision took on this pass, and
    /// what was skipped to go over again, which brings the first of them back.
    @ViewBuilder private var finished: some View {
        let reviewed = env.triage.reviewed(queue: queue)
        let kept = library.keptInbox(kept: library.kept(by: env.triage), now: env.now).count { !env.actions.isClosing($0.id) }
        let message: String? = if reviewed > 0 { nil }
            else if kept > 0 { "You skipped \(kept == 1 ? "1 task" : "\(kept) tasks") to go over again." }
            else { "Nothing is waiting in the Inbox." }
        TriageFinished(title: "Inbox triaged", message: message, reviewed: reviewed,
                       tally: env.triage.tally(queue: queue), fills: false) {
            if kept > 0 {
                Button { env.triage.reviewKept() } label: {
                    OLPrimaryLabel("Review what you skipped", block: true)
                }
                .olPrimaryButton(block: true)
                .padding(.top, 8)
                .accessibilityIdentifier("inbox.reviewKept")
            }
        }
    }
}
