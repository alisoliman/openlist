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

struct HandoffBookmark: View {
    let row: HandoffFindings.Option
    @Binding var selection: Set<Int>

    var body: some View {
        let kept = selection.contains(row.id)
        return Button {
            if kept { selection.remove(row.id) }
            else { selection.insert(row.id) }
        } label: {
            Image(systemName: kept ? "bookmark.fill" : "bookmark")
                .font(.body.weight(.medium))
                .foregroundStyle(kept ? HandoffStyle.ink : HandoffStyle.muted)
                .frame(width: HandoffStyle.hit, height: HandoffStyle.hit)
                .background(kept ? HandoffStyle.well : .clear, in: .circle)
                .contentShape(.circle)
        }
        .handoffPress()
        .accessibilityLabel(kept ? "Remove \(row.title) from shortlist" : "Shortlist \(row.title)")
        .accessibilityAddTraits(kept ? .isSelected : [])
        .accessibilityIdentifier("handoff.keep.\(row.id)")
        .help(kept ? "Remove from shortlist" : "Keep this option")
    }
}

struct HandoffComparison: View {
    let findings: HandoffFindings
    let sources: [HandoffDraft.Source]
    @Binding var selection: Set<Int>
    @Environment(\.dynamicTypeSize) private var type
    #if os(iOS)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded: Int? = 0
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(findings.blocks.indices, id: \.self) { block in
                switch findings.blocks[block] {
                case .prose(let text):
                    HandoffCitedText(text: text, sources: sources)
                        .lineSpacing(3)
                case .options(let rows):
                    #if os(macOS)
                    if !type.isAccessibilitySize, (2...3).contains(rows.count), let first = rows.first {
                        table(rows, fields: first.fields)
                    } else {
                        stack(rows, block: block)
                    }
                    #else
                    if rows.count > 1, findings.comparisonPreview != nil, type < .xxLarge {
                        choices(rows)
                    } else {
                        stack(rows, block: block)
                    }
                    #endif
                }
            }
        }
        .font(HandoffStyle.body)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("handoff.result")
    }

    private func stack(_ rows: [HandoffFindings.Option], block: Int) -> some View {
        ForEach(rows.indices, id: \.self) { row in
            option(rows[row])
                .accessibilityIdentifier("handoff.option.\(block).\(row)")
        }
    }

    #if os(macOS)
    /// Align fields across a short comparison. Arbitrary notes, wide tables
    /// and accessibility sizes keep the stacked reading and selection order.
    private func table(_ rows: [HandoffFindings.Option], fields: [HandoffFindings.Field]) -> some View {
        VStack(spacing: 0) {
            line("", rows: rows) { row in
                HStack(alignment: .center, spacing: 4) {
                    HandoffCitedText(text: row.title, sources: sources)
                        .font(.system(size: NXType.subhead, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    HandoffBookmark(row: row, selection: $selection)
                }
            }
            ForEach(fields.indices, id: \.self) { column in
                Divider()
                line(fields[column].label, rows: rows) { row in
                    HandoffCitedText(text: row.fields[column].value, sources: sources)
                        .font(column == 0 ? HandoffStyle.body.weight(.medium) : HandoffStyle.body)
                        .lineSpacing(2)
                        .accessibilityLabel("\(row.title), \(fields[column].label), \(row.fields[column].value)")
                }
            }
            if rows.contains(where: { !$0.sourceIndices(count: sources.count).isEmpty }) {
                Divider()
                line("Sources", rows: rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(row.sourceIndices(count: sources.count), id: \.self) { index in
                            let source = sources[index]
                            Link(destination: source.url) {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.up.right")
                                    Text(verbatim: source.url.host ?? source.title).lineLimit(1).truncationMode(.middle)
                                    Text("[\(index + 1)]")
                                }
                                .font(HandoffStyle.meta.weight(.medium))
                                .frame(minHeight: 26)
                                .contentShape(.rect)
                            }
                            .handoffPress()
                            .help(Text(verbatim: source.title))
                            .accessibilityLabel("Source \(index + 1), \(source.title), \(source.url.host ?? "")")
                            .accessibilityIdentifier("handoff.optionSource.\(index)")
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("handoff.comparison")
    }

    private func line<Cell: View>(_ name: String, rows: [HandoffFindings.Option],
                                  @ViewBuilder cell: @escaping (HandoffFindings.Option) -> Cell) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(verbatim: name)
                .font(HandoffStyle.meta.weight(.medium))
                .foregroundStyle(HandoffStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 106, alignment: .leading)
                .padding(.vertical, 13)
            ForEach(rows) { row in
                cell(row)
                    .padding(.vertical, 11)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(selection.contains(row.id) ? HandoffStyle.well : Color.clear)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
    #endif

    #if os(iOS)
    /// Keep each option and its first fact in view without hiding the
    /// information that explains it. Expanding a row never shortlists it.
    private func choices(_ rows: [HandoffFindings.Option]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                if row.id != rows.first?.id { Divider() }
                let open = expanded == row.id
                HStack(spacing: 4) {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                            expanded = open ? nil : row.id
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(HandoffStyle.muted)
                                .rotationEffect(.degrees(open ? 90 : 0))
                            Text(verbatim: row.title).font(.headline)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            if let first = row.fields.first {
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(verbatim: first.label).font(HandoffStyle.meta)
                                        .foregroundStyle(HandoffStyle.muted)
                                    Text(verbatim: first.value).monospacedDigit()
                                }
                                .multilineTextAlignment(.trailing)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                        .padding(.vertical, 6)
                        .contentShape(.rect)
                    }
                    .handoffPress()
                    .accessibilityLabel(Text(verbatim: row.title))
                    .accessibilityValue(factSummary(row, open: open))
                    .accessibilityHint(open ? "Hide details and sources" : "Show details and sources")
                    .accessibilityIdentifier("handoff.optionDetails.\(row.id)")
                    HandoffBookmark(row: row, selection: $selection)
                }
                if open {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(row.fields.indices.dropFirst(), id: \.self) { index in
                            detail(row.fields[index])
                        }
                        optionSources(row.sourceIndices(count: sources.count))
                    }
                    .font(.subheadline)
                    .padding(.trailing, 8)
                    .padding(.bottom, 6)
                    .transition(.opacity)
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .background(HandoffStyle.well, in: .rect(cornerRadius: 16))
    }

    private func factSummary(_ row: HandoffFindings.Option, open: Bool) -> String {
        let status = open ? "Expanded" : "Collapsed"
        guard let fact = row.fields.first else { return status }
        return "\(fact.label) \(fact.value), \(status)"
    }
    #endif

    private func option(_ row: HandoffFindings.Option) -> some View {
        let links = row.sourceIndices(count: sources.count)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                HandoffCitedText(text: row.title, sources: sources)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                HandoffBookmark(row: row, selection: $selection)
            }
            ForEach(row.fields.indices, id: \.self) { index in
                detail(row.fields[index])
            }
            optionSources(links)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, links.isEmpty ? 16 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HandoffStyle.well, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func optionSources(_ links: [Int]) -> some View {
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

    private func detail(_ field: HandoffFindings.Field) -> some View {
        #if os(macOS)
        let stacked = type.isAccessibilitySize || field.label.count > 30
        let labelWidth: CGFloat? = stacked ? nil : 112
        #else
        let stacked = type >= .xxLarge || field.label.count > 16
        let labelWidth: CGFloat? = stacked ? nil : 88
        #endif
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                             : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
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
