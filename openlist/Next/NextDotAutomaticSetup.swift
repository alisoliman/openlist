//
//  NextDotAutomaticSetup.swift
//  openlist
//

#if canImport(OpenlistMCP)
import AppKit
import SwiftUI

/// Show only the decision at hand. Setup, a verified subscription and an
/// actual pickup are different milestones. A window opening sends nothing.
struct NXDotAutomaticSetup: View {
    let service: DotMCPService
    let subscribed: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var invitation: DotInvitation?
    @State private var handedOff = false
    @State private var checking = false
    @State private var problem: String?
    @State private var justChecked = false

    private enum Step { case start, prepare, approve, subscribe, ready }
    private var step: Step {
        if service.site != nil { return subscribed ? .ready : .subscribe }
        if invitation != nil { return .approve }
        return handedOff ? .prepare : .start
    }

    private var title: String {
        switch step {
        case .start: "Connect my dot"
        case .prepare: "Finish in ChatGPT"
        case .approve: "Connect this Mac?"
        case .subscribe: "Ask your dot to listen"
        case .ready: justChecked ? "Your dot is listening" : "Automatic pickup"
        }
    }

    private var detail: String {
        switch step {
        case .start: "ChatGPT will set up a private Site. Come back here to connect this Mac."
        case .prepare: "Send the prepared request in ChatGPT Desktop. Come back here to approve the connection."
        case .approve: "Only handoff IDs go to this Site. Your dot picks up the details on this Mac."
        case .subscribe: "Open your private Site for a request to send your dot. Then check the connection here."
        case .ready: "Press H on a task and choose My dot. Keep Openlist and ChatGPT open on this Mac."
        }
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 54, height: 54)
                HStack(spacing: 5) {
                    ForEach(0..<6) { index in
                        Circle().fill(index < (step == .ready ? 6 : 3) ? NX.textSecondary : NX.textSecondary.opacity(0.25))
                            .frame(width: 3, height: 3)
                    }
                }
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 0.81, green: 0.93, blue: 1),
                            Color(red: 0.35, green: 0.50, blue: 1), Color(red: 0.28, green: 0.15, blue: 0.72)],
                            center: UnitPoint(x: 0.33, y: 0.22), startRadius: 0, endRadius: 37))
                    .frame(width: 42, height: 42)
                    .shadow(color: .indigo.opacity(0.22), radius: 8, y: 3)
                    .overlay { if step == .ready { Image(systemName: "checkmark").bold().foregroundStyle(.white) } }
            }
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                NXPanelTitle(title)
                if let host = (service.site ?? invitation?.site)?.host, step == .approve || step == .ready {
                    Text(verbatim: host).fontWeight(.medium).foregroundStyle(NX.ink)
                }
                Text(detail).foregroundStyle(NX.textSecondary).lineSpacing(2)
                if let problem { Text(problem).foregroundStyle(NX.redText).accessibilityLabel("Connection issue. " + problem) }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if step != .ready {
                    Button(step == .approve ? "Decline" : "Close") {
                        if step == .approve { DotInvitation.clear() }
                        dismiss()
                    }
                    .buttonStyle(NXPanelButtonStyle(kind: .quiet))
                    .keyboardShortcut(.cancelAction)
                }
                if checking {
                    ProgressView().controlSize(.small).accessibilityLabel("Checking connection")
                } else {
                    switch step {
                    case .start:
                        Button("Continue in ChatGPT", action: begin)
                            .buttonStyle(NXPanelButtonStyle(kind: .primary))
                            .accessibilityIdentifier("dot.startSetup")
                    case .prepare:
                        Button("Check again") {
                            reload()
                            if invitation == nil { problem = "Still waiting for ChatGPT to set up this Mac." }
                        }.buttonStyle(NXPanelButtonStyle(kind: .primary))
                    case .approve:
                        Button("Connect") { checking = true }
                            .buttonStyle(NXPanelButtonStyle(kind: .primary))
                            .accessibilityIdentifier("dot.confirmSite")
                    case .subscribe:
                        if let origin = service.site?.origin, let url = URL(string: origin) {
                            Link("Open Site", destination: url).buttonStyle(NXPanelButtonStyle(kind: .secondary))
                        }
                        Button("Check connection") { checking = true }
                            .buttonStyle(NXPanelButtonStyle(kind: .primary))
                            .accessibilityIdentifier("dot.checkSite")
                    case .ready:
                        if !justChecked {
                            Button("Check connection") { checking = true }
                                .buttonStyle(NXPanelButtonStyle(kind: .quiet))
                                .accessibilityIdentifier("dot.checkSite")
                        }
                        Button("Done") { dismiss() }
                            .buttonStyle(NXPanelButtonStyle(kind: .primary))
                            .keyboardShortcut(.defaultAction)
                    }
                }
            }
            .disabled(checking)
        }
        .padding(26)
        .font(.system(size: NXType.body))
        .frame(width: 414)
        .background(NX.card)
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in reload() }
        .task(id: checking) {
            guard checking else { return }
            defer { checking = false }
            problem = nil
            let offer = service.site == nil ? invitation : nil
            do {
                let ready = try await service.pair(offer)
                justChecked = ready
                if offer != nil { DotInvitation.clear(); invitation = nil }
                else if !ready { problem = "Your dot hasn’t subscribed yet." }
            } catch is CancellationError {
            } catch DotMCPService.PairError.pending {
                problem = service.enabled
                    ? "ChatGPT is set up for a different queue. Update its local connection first."
                    : "Remove the old handoff connection from ChatGPT and start setup again."
            } catch DotMCPService.PairError.keychain {
                problem = "Unlock Keychain and try again."
            } catch {
                problem = "Couldn’t verify this connection. Check ChatGPT and try again."
            }
        }
    }

    private func reload() {
        if !checking, service.site == nil {
            invitation = DotInvitation.pending()
            if invitation != nil { problem = nil }
        }
    }

    private func begin() {
        guard let guide = Bundle.main.url(forResource: "CONNECT", withExtension: "md", subdirectory: "OpenlistPickup") else {
            problem = "Setup files are missing. Reinstall Openlist and try again."
            return
        }
        let prompt = """
        Connect my dot to \(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Openlist") for drafts only. \\
        Follow the setup guide at \(guide.path). Ask before creating the private Site or changing settings. \\
        Keep keys private and leave the final connection to me.
        """
        var parts = URLComponents(string: "codex://new")
        parts?.queryItems = [URLQueryItem(name: "prompt", value: prompt)]
        guard let url = parts?.url else { return }
        openURL(url) { accepted in
            if accepted { handedOff = true; problem = nil }
            else { problem = "Install ChatGPT Desktop on this Mac to continue." }
        }
    }
}
#endif
