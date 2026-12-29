//
//  HandoffFindingViews.swift
//  openlist
//

import SwiftUI

/// Do not render model-provided markup. Only numbered references in the
/// validated source list can become links, including inside comparisons.
struct HandoffCitedText: View {
    let text: String
    let sources: [HandoffDraft.Source]

    var body: some View {
        Text(citedText)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var citedText: AttributedString {
        var output = AttributedString()
        var start = text.startIndex
        for match in text.matches(of: /\[(\d{1,3})\]/) {
            guard let number = Int(match.1), number > 0, number <= sources.count else { continue }
            output += AttributedString(text[start..<match.range.lowerBound])
            var marker = AttributedString(match.0)
            marker.link = sources[number - 1].url
            marker.underlineStyle = .single
            output += marker
            start = match.range.upperBound
        }
        output += AttributedString(text[start...])
        return output
    }
}

struct HandoffComparison: View {
    let findings: HandoffFindings
    let sources: [HandoffDraft.Source]
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(findings.blocks.indices, id: \.self) { block in
                switch findings.blocks[block] {
                case .prose(let text):
                    HandoffCitedText(text: text, sources: sources)
                        .lineSpacing(3)
                case .options(let rows):
                    ForEach(rows.indices, id: \.self) { row in
                        option(rows[row])
                            .accessibilityIdentifier("handoff.option.\(block).\(row)")
                    }
                }
            }
        }
        .font(HandoffStyle.body)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("handoff.result")
    }

    private func option(_ row: HandoffFindings.Option) -> some View {
        let links = row.sourceIndices(count: sources.count)
        return VStack(alignment: .leading, spacing: 12) {
            HandoffCitedText(text: row.title, sources: sources)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(row.fields.indices, id: \.self) { index in
                detail(row.fields[index])
            }
            if !links.isEmpty {
                Divider()
                ForEach(links, id: \.self) { index in
                    let source = sources[index]
                    Link(destination: source.url) {
                        HStack(spacing: 7) {
                            Image(systemName: "arrow.up.right")
                            Text(verbatim: source.url.host ?? source.title)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Text("[\(index + 1)]")
                        }
                        .font(HandoffStyle.meta.weight(.medium))
                        .frame(minHeight: HandoffStyle.hit)
                        .contentShape(.rect)
                    }
                    .handoffPress()
                    .help(Text(verbatim: source.title))
                    .accessibilityLabel("Source \(index + 1), \(source.title), \(source.url.host ?? "")")
                    .accessibilityIdentifier("handoff.optionSource.\(index)")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, links.isEmpty ? 16 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HandoffStyle.well, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }

    private func detail(_ field: HandoffFindings.Field) -> some View {
        #if os(macOS)
        let stacked = type.isAccessibilitySize || field.label.count > 30
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                             : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        let labelWidth: CGFloat? = stacked ? nil : 112
        #else
        let layout = VStackLayout(alignment: .leading, spacing: 3)
        let labelWidth: CGFloat? = nil
        #endif
        return layout {
            Text(verbatim: field.label)
                .font(HandoffStyle.meta.weight(.medium))
                .foregroundStyle(HandoffStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: labelWidth, alignment: .leading)
            HandoffCitedText(text: field.value, sources: sources)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
