//
//  WidgetRing.swift
//  OpenlistiOSWidget
//

import SwiftUI
import WidgetKit

/// Progress as a ring for the widgets, the app's `OLProgressRing` drawn
/// with a fixed palette: the arc runs clockwise from twelve on a `sunken`
/// track, with a solid accent arc and `content` in its middle. A `value` of 0 is the empty
/// track: the skeleton of a day not begun.
///
/// Tinted and vibrant Home and Lock Screens draw every shape in one colour,
/// so there the track goes faint and only the arc takes the accent: the
/// progress still reads by its length (Widgets › Appearances).
struct WidgetRing<Content: View>: View {
    let value: Double
    let palette: OLPalette
    var lineWidth: CGFloat = 6
    @ViewBuilder var content: Content
    @Environment(\.widgetRenderingMode) private var renderingMode

    init(value: Double, palette: OLPalette, lineWidth: CGFloat = 6, @ViewBuilder content: () -> Content) {
        self.value = value
        self.palette = palette
        self.lineWidth = lineWidth
        self.content = content()
    }

    var body: some View {
        let fraction = min(1, max(0, value.isFinite ? value : 0))
        let fullColor = renderingMode == .fullColor
        ZStack {
            Circle()
                .stroke(fullColor ? palette.sunken : palette.ink.opacity(0.22), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(fullColor ? palette.accent : palette.ink,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            content
                .padding(lineWidth * 1.5)
        }
        .padding(lineWidth / 2)
    }
}

extension WidgetRing where Content == EmptyView {
    init(value: Double, palette: OLPalette, lineWidth: CGFloat = 6) {
        self.init(value: value, palette: palette, lineWidth: lineWidth) { EmptyView() }
    }
}

/// Tabular figures use the system face, so
/// a count that changes keeps its width.
extension Font {
    static func widgetFigure(_ style: Font.TextStyle, weight: Font.Weight = .medium) -> Font {
        .system(style, weight: weight).monospacedDigit()
    }
}
