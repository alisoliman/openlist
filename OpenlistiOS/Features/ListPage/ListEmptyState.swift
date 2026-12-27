//
//  ListEmptyState.swift
//  OpenlistiOS
//

import SwiftUI

/// A phone offers a row where the first task will go (`PhoneEmptyList`).
/// On iPad the same action sits with the empty message.
struct ListEmptyState: View {
    let showsRow: Bool
    let add: () -> Void
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .callout) private var ring: CGFloat = 24
    @State private var shown = false

    /// What the page says under the row.
    static let message = "Nothing here yet.\nTap the row, or hold + and say it."

    var body: some View {
        Group {
            if showsRow {
                phone
            } else {
                VStack(spacing: 4) {
                    Text("Nothing here yet.")
                        .font(.callout)
                        .foregroundStyle(OL.muted)
                        .accessibilityIdentifier("list.empty")
                    Button("New task", action: add)
                        .buttonStyle(.olLink(strong: true))
                        .accessibilityHint("Adds a task to this list.")
                        .accessibilityIdentifier("list.newTask")
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, dynamicTypeSize.isAccessibilitySize ? 40 : 130)
            }
        }
        .opacity(shown ? 1 : 0)
        .onAppear { withAnimation(style.fading(OLStyle.smooth.delay(0.05))) { shown = true } }
    }

    private var phone: some View {
        VStack(spacing: 0) {
            Button(action: add) {
                HStack(spacing: 14) {
                    Circle()
                        .strokeBorder(OL.lineStrong, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .frame(width: min(ring, 32), height: min(ring, 32))
                    Text("New task")
                        .font(OLFont.rowTitle)
                        .foregroundStyle(OL.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 52)
                .contentShape(.rect)
            }
            .buttonStyle(OLPressStyle())
            .accessibilityLabel("New task")
            .accessibilityHint("Adds a task to this list.")
            .accessibilityIdentifier("list.newTask")
            .padding(.horizontal, OLMetrics.contentInset)
            .offset(y: shown || style.reduceMotion ? 0 : 8)
            Text(Self.message)
                .font(OLFont.note)
                .foregroundStyle(OL.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                // As the artboard sets it: well under the row, in the
                // page's middle; nearer at the largest sizes.
                .padding(.top, dynamicTypeSize.isAccessibilitySize ? 40 : 130)
                .accessibilityIdentifier("list.empty")
        }
    }
}
