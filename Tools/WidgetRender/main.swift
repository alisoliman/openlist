//
//  main.swift
//  Widget render harness
//
//  Draws widget views as the Home Screen and desktop show them: on the
//  `Widgets` artboard's ground at its sizes, and at the smaller sizes macOS
//  measures, in light, dark, the desktop's dimmed (vibrant) look, and the
//  iPhone's tinted and clear Home Screens.
//  Usage: widget-render <output-dir> [design|real]
//

import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

let arguments = CommandLine.arguments
/// Both sizes unless the second argument picks one.
let canvases: [RenderCanvas]? = switch arguments.count {
case 2: RenderCanvas.allCases
case 3 where arguments[2] == "design": [.design]
case 3 where arguments[2] == "real": [.measured]
default: nil
}
guard let canvases else {
    FileHandle.standardError.write(Data("usage: widget-render <output-dir> [design|real]\n".utf8))
    exit(2)
}
let output = URL(fileURLWithPath: arguments[1], isDirectory: true)

var cases: [RenderCase] = []
#if RENDER_TODAY
cases += TodayWidget.renderCases
#endif
#if RENDER_UPNEXT
cases += UpNextWidget.renderCases
#endif
#if RENDER_QUICKADD
cases += QuickAddWidget.renderCases
#endif
#if RENDER_LIST
cases += ListWidget.renderCases
#endif
#if RENDER_AGENDA
cases += AgendaWidget.renderCases
#endif
#if RENDER_SUMMARY
cases += SummaryWidget.renderCases
#endif
#if RENDER_ACTIVITY
cases += ActivityWidget.renderCases
#endif
#if RENDER_LIVE
cases += FocusActivityRender.cases
#endif
// With OPENLIST_RENDER_SNAPSHOT, each kind and size once more, drawing
// what the app published: "upnext-small-real-app-light.png".
if let app = SnapshotEntry.app {
    var seen = Set<String>()
    cases += cases.filter { $0.size == nil && seen.insert("\($0.kind) \($0.family)").inserted }.map { $0.drawing(app, state: "app") }
}

/// How a widget is shown: the style it draws with, and what's round it.
enum RenderMode: String, CaseIterable {
    case light, dark
    /// The Mac desktop in the background: vibrant greys on a frosted plate.
    case dimmed
    /// The iPhone's tinted Home Screen: one tint over a dark plate.
    case tinted
    /// The iPhone's clear Home Screen: white on clear glass over the wallpaper.
    case clear

    var style: WidgetStyle.Mode {
        switch self {
        case .light: .light
        case .dark: .dark
        default: .vibrant
        }
    }
}

/// The artboard's ground behind a widget, with its 26-point corner and
/// shadow, 24 points round it.
struct Desktop: View {
    let renderCase: RenderCase
    let mode: RenderMode
    let size: CGSize

    var body: some View {
        let family = renderCase.family
        let style = WidgetStyle(mode: mode.style, showsBackground: mode != .clear)
        let shape = RoundedRectangle(cornerRadius: renderCase.size == nil ? WidgetMetrics.cornerRadius : 28, style: .continuous)
        Group {
            if renderCase.size != nil {
                // The Live Activity and Dynamic Island draw their own ground.
                renderCase.draw(renderCase.entry, family, style)
                    .frame(width: size.width, height: size.height)
                    .environment(\.widgetStyle, style)
                    .dynamicTypeSize(...WidgetType.largest)
            } else {
                WidgetCanvas(family: family, style: style) {
                    renderCase.draw(renderCase.entry, family, style)
                }
                .frame(width: size.width, height: size.height)
                .background(plate, in: shape)
                .clipShape(shape)
                .overlay(shape.strokeBorder(rim, lineWidth: 0.5))
                .colorMultiply(mode == .tinted ? WidgetStyle.rgb(0xA9C8FF) : .white)
                .compositingGroup()
                .shadow(color: shadow.color, radius: shadow.radius, y: shadow.y)
            }
        }
        .padding(24)
        .background(backdrop)
        .environment(\.colorScheme, mode == .light ? .light : .dark)
    }

    private var plate: Color {
        switch mode {
        case .light: WidgetStyle.light.bg
        case .dark: WidgetStyle.dark.bg
        case .dimmed: WidgetStyle.rgb(0xFFFFFF, 0.16)
        case .tinted: WidgetStyle.rgb(0x1E2430, 0.92)
        case .clear: WidgetStyle.rgb(0xFFFFFF, 0.1)
        }
    }

    private var rim: Color {
        switch mode {
        case .light: .black.opacity(0.04)
        case .dark: .white.opacity(0.07)
        default: .white.opacity(0.3)
        }
    }

    private var shadow: (color: Color, radius: CGFloat, y: CGFloat) {
        switch mode {
        // The artboard's 0 18px 40px rgba(30,30,60,.12).
        case .light: (WidgetStyle.rgb(0x1E1E3C, 0.12), 20, 18)
        case .dark: (.black.opacity(0.4), 20, 14)
        default: (.clear, 0, 0)
        }
    }

    /// The artboard's ground: #C9CCD6 with a lilac light top left and a
    /// peach one bottom right; a night version for dark; a wallpaper for the
    /// iPhone's tinted and clear screens.
    private var backdrop: some View {
        let (base, first, second): (UInt32, UInt32, UInt32) = switch mode {
        case .light: (0xC9CCD6, 0xE7D9F2, 0xF4D9C6)
        case .dark: (0x15151B, 0x2A2238, 0x3A2A22)
        case .dimmed: (0x6E6880, 0x9A92A6, 0x4E4A5E)
        case .tinted: (0x0E1420, 0x1C2A44, 0x14202E)
        case .clear: (0x3D5A80, 0x98C1D9, 0xE0A890)
        }
        return ZStack {
            WidgetStyle.rgb(base)
            RadialGradient(colors: [WidgetStyle.rgb(first), WidgetStyle.rgb(first, 0)], center: UnitPoint(x: 0.15, y: 0.15),
                           startRadius: 0, endRadius: 420)
            RadialGradient(colors: [WidgetStyle.rgb(second), WidgetStyle.rgb(second, 0)], center: UnitPoint(x: 0.9, y: 0.9),
                           startRadius: 0, endRadius: 420)
        }
    }
}

func write(_ image: CGImage, to url: URL) -> Bool {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination)
}

try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
var failures = 0
for canvas in canvases {
    for renderCase in cases {
        // The Live Activity has one size.
        if renderCase.size != nil, canvas == .measured { continue }
        LiveClock.renderNow = renderCase.entry.date
        // Every mode at the default text size, and light at an accessibility
        // size, which the widgets clamp to the largest their layouts hold.
        let passes = RenderMode.allCases.map { ($0, DynamicTypeSize.large) } + [(RenderMode.light, .accessibility3)]
        for (mode, typeSize) in passes {
            let name = renderCase.name(canvas: canvas)
            let suffix = typeSize == .large ? mode.rawValue : "ax-\(mode.rawValue)"
            let file = output.appendingPathComponent("\(name)-\(suffix).png")
            let desktop = Desktop(renderCase: renderCase, mode: mode, size: renderCase.size ?? canvas.size(for: renderCase.family))
                .environment(\.dynamicTypeSize, typeSize)
            let renderer = ImageRenderer(content: desktop)
            renderer.scale = 2
            if let image = renderer.cgImage, write(image, to: file) {
                print(file.path)
            } else {
                FileHandle.standardError.write(Data("Could not render \(file.lastPathComponent)\n".utf8))
                failures += 1
            }
        }
    }
}
if cases.isEmpty { FileHandle.standardError.write(Data("No render cases compiled in\n".utf8)) }
exit(failures == 0 && !cases.isEmpty ? 0 : 1)
