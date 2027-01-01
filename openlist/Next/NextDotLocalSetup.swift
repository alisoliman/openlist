//
//  NextDotLocalSetup.swift
//  openlist
//

#if canImport(OpenlistMCP)
import SwiftUI

/// Stay open when the person switches to ChatGPT. Only fetch a value on
/// explicit copy. In particular, the token never becomes view or label state.
struct NXDotLocalSetup: View {
    let copy: (DotMCPService.Configuration) -> Bool
    @State private var copied: DotMCPService.Configuration?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ChatGPT Desktop → Settings → MCP servers → Add server")
                .font(HandoffStyle.label)
                .accessibilityAddTraits(.isHeader)
            Text("Choose STDIO for \(DotInbox.serverName).")
            HStack(spacing: 8) {
                field(.name, "Copy name")
                field(.command, "Copy command")
            }
            Text("Environment variables")
                .font(HandoffStyle.label)
                .accessibilityAddTraits(.isHeader)
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    field(.urlKey, "OPENLIST_MCP_URL", key: true)
                    field(.url, "Copy URL")
                }
                GridRow {
                    field(.tokenKey, "OPENLIST_MCP_TOKEN", key: true)
                    field(.token, "Copy token")
                }
            }
            Text("Save, then choose Restart. Keep the token out of chat.")
                .foregroundStyle(NX.textSecondary)
        }
        .font(.body)
        .foregroundStyle(NX.textStrong)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 4, leading: 14, bottom: 14, trailing: 14))
        .task(id: copied) {
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { copied = nil }
        }
    }

    private func field(_ part: DotMCPService.Configuration, _ title: String, key: Bool = false) -> some View {
        let action = key ? "Copy variable name \(title)" : title
        return Button(title, systemImage: copied == part ? "checkmark" : "doc.on.doc") {
            copied = copy(part) ? part : nil
        }
        .accessibilityLabel(action)
        .accessibilityValue(copied == part ? "Copied" : "")
        .help("\(action) on this Mac for one minute")
        .accessibilityIdentifier("settings.dotLocal.\(part)")
    }
}
#endif
