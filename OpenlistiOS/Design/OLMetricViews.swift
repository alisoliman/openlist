//
//  OLMetricViews.swift
//  OpenlistiOS
//

import Charts
import SwiftUI

// MARK: - Hero metric

/// A figure that is the screen's subject (ios-taste: hierarchy through
/// scale): bold rounded tabular digits at display size, its unit in small
/// capitals beside it and its label under, both whispering in `muted`. The
/// digits roll as the value changes, unless motion is reduced. VoiceOver
/// reads it as one: "Done today, 12 tasks".
///
///     OLHeroMetric(847, unit: "min", label: "Focused this week", tint: OL.accentText)
///     OLHeroMetric("1:24", value: 84, unit: "left", scale: .stat)
struct OLHeroMetric: View {
    enum Scale: Hashable {
        /// 60 pt, growing to 96 with Dynamic Type: the one figure a dashboard is about.
        case hero
        /// The large title's 34 pt: a stat card's figure.
        case stat
        /// The title 2's 22 pt: a figure in a small card or a row.
        case small
    }

    let text: String
    let value: Double
    var unit: String?
    var label: String?
    var tint: Color
    var scale: Scale
    var alignment: HorizontalAlignment
    @Environment(\.olStyle) private var style

    /// A count.
    init(_ value: Int, unit: String? = nil, label: String? = nil, tint: Color = OL.ink, scale: Scale = .hero,
         alignment: HorizontalAlignment = .leading) {
        self.init(value.formatted(), value: Double(value), unit: unit, label: label, tint: tint, scale: scale,
                  alignment: alignment)
    }

    /// A figure already formatted, such as a duration, with the value its
    /// digits roll by.
    init(_ text: String, value: Double, unit: String? = nil, label: String? = nil, tint: Color = OL.ink,
         scale: Scale = .hero, alignment: HorizontalAlignment = .leading) {
        self.text = text
        self.value = value
        self.unit = unit
        self.label = label
        self.tint = tint
        self.scale = scale
        self.alignment = alignment
    }

    var body: some View {
        VStack(alignment: alignment, spacing: scale == .hero ? 4 : 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                figure
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText(value: value))
                if let unit {
                    Text(unit)
                        .font(OLFont.unit)
                        .foregroundStyle(OL.muted)
                        .fixedSize()
                }
            }
            if let label {
                Text(label)
                    .font(OLFont.meta)
                    .foregroundStyle(OL.muted)
                    .multilineTextAlignment(alignment == .center ? .center : .leading)
            }
        }
        .animation(style.animation(.snappy(duration: 0.35)), value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label ?? spoken)
        .accessibilityValue(label == nil ? "" : spoken)
    }

    @ViewBuilder private var figure: some View {
        switch scale {
        case .hero: Text(text).olHeroFont()
        case .stat: Text(text).font(OLFont.stat)
        case .small: Text(text).font(OLFont.statSmall)
        }
    }

    private var spoken: String { unit.map { "\(text) \($0)" } ?? text }
}

// MARK: - Sparkline

/// A trend in a line, with no axes (Fitness's and Health's inline charts):
/// the values left to right, the area under them fading out, the last one
/// marked. The preview IS the data: put it in the card beside its figure,
/// not behind a link. VoiceOver reads its range and offers the audio graph.
struct OLSparkline: View {
    let values: [Double]
    /// What it charts, for VoiceOver: "Tasks done per day".
    let label: String
    var tint: Color = OL.accentText
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 44

    init(_ values: [Double], label: String, tint: Color = OL.accentText) {
        self.values = values
        self.label = label
        self.tint = tint
    }

    var body: some View {
        Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                AreaMark(x: .value("Index", index), y: .value(label, value))
                    .foregroundStyle(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Index", index), y: .value(label, value))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            if let last = values.last {
                PointMark(x: .value("Index", values.count - 1), y: .value(label, last))
                    .foregroundStyle(tint)
                    .symbolSize(36)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartYScale(domain: domain)
        .frame(height: min(height, 88))
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(summary)
        .accessibilityChartDescriptor(OLSparklineDescriptor(values: values, label: label))
    }

    /// From zero, so a flat week doesn't look like a cliff.
    private var domain: ClosedRange<Double> {
        let high = values.max() ?? 1
        return min(0, values.min() ?? 0)...max(high, 1)
    }

    private var summary: String {
        guard let first = values.first, let last = values.last, let high = values.max() else { return "No data" }
        return "From \(first.formatted()) to \(last.formatted()), highest \(high.formatted())"
    }
}

/// The sparkline's audio graph.
private struct OLSparklineDescriptor: AXChartDescriptorRepresentable {
    let values: [Double]
    let label: String

    func makeChartDescriptor() -> AXChartDescriptor {
        let high = max(values.max() ?? 1, 1)
        let x = AXNumericDataAxisDescriptor(title: "Position", range: 0...Double(max(1, values.count - 1)),
                                            gridlinePositions: []) { "\(Int($0) + 1)" }
        let y = AXNumericDataAxisDescriptor(title: label, range: min(0, values.min() ?? 0)...high,
                                            gridlinePositions: []) { $0.formatted() }
        let series = AXDataSeriesDescriptor(name: label, isContinuous: true,
                                            dataPoints: values.enumerated().map { .init(x: Double($0.offset), y: $0.element) })
        return AXChartDescriptor(title: label, summary: nil, xAxis: x, yAxis: y, additionalAxes: [], series: [series])
    }
}

// MARK: - Composition bar

/// How a whole splits (time per list, done by section): one bar of coloured
/// segments 2 pt apart, and a legend of each part's name and share. With
/// Differentiate Without Color on, each part also wears a shape, in the bar
/// and its legend, so no part is told by colour alone.
struct OLCompositionBar: View {
    struct Segment: Identifiable {
        let label: String
        let value: Double
        let color: Color
        var id: String { label }

        /// Give each part one of the collection's `text` tones
        /// (`OL.collection[i].text`), which hold their contrast on every surface.
        init(_ label: String, value: Double, color: Color) {
            self.label = label
            self.value = value
            self.color = color
        }
    }

    let segments: [Segment]
    /// What the whole is, for VoiceOver: "Time by list".
    let label: String
    var showsLegend = true
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiates
    @ScaledMetric(relativeTo: .caption) private var barHeight: CGFloat = 12

    static let shapes = ["circle.fill", "square.fill", "triangle.fill", "diamond.fill", "hexagon.fill", "seal.fill"]

    init(_ segments: [Segment], label: String, showsLegend: Bool = true) {
        self.segments = segments
        self.label = label
        self.showsLegend = showsLegend
    }

    var body: some View {
        let total = max(segments.map(\.value).reduce(0, +), .leastNonzeroMagnitude)
        let height = differentiates ? max(barHeight, 18) : barHeight
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { proxy in
                let gaps = CGFloat(max(0, segments.count - 1)) * 2
                HStack(spacing: 2) {
                    ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                        let width = max(segment.value > 0 ? 4 : 0, (proxy.size.width - gaps) * segment.value / total)
                        segment.color
                            .frame(width: width)
                            .overlay {
                                if differentiates && width >= height {
                                    Image(systemName: Self.shapes[index % Self.shapes.count])
                                        .font(.system(size: height * 0.5, weight: .bold))
                                        .foregroundStyle(OL.surface)
                                }
                            }
                    }
                }
            }
            .frame(height: height)
            .clipShape(.capsule)
            if showsLegend || differentiates {
                OLFlowLayout(spacing: 14, lineSpacing: 6) {
                    ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                        HStack(spacing: 5) {
                            Image(systemName: differentiates ? Self.shapes[index % Self.shapes.count] : "circle.fill")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(segment.color)
                            Text(segment.label).foregroundStyle(OL.ink)
                            Text(segment.value / total, format: .percent.precision(.fractionLength(0)))
                                .foregroundStyle(OL.muted)
                                .monospacedDigit()
                        }
                        .font(OLFont.meta)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(segments.map {
            "\($0.label) \(($0.value / total).formatted(.percent.precision(.fractionLength(0))))"
        }.joined(separator: ", "))
    }
}
