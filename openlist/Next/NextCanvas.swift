//
//  NextCanvas.swift
//  openlist
//
//  The design canvas's shared pieces: the ground and its two lights,
//  glass for what floats, the progress ring lists and Today draw as their
//  icon, and the quiet 32pt icon button.
//

import SwiftUI

/// The window's fixed geometry: the sidebar card sits 16pt in from the
/// window's edges, 244pt wide (224 inside its 10pt sides), 14pt before the page.
enum NXShellMetrics {
    static let inset: CGFloat = 16
    static let sidebarWidth: CGFloat = 244
    static let gap: CGFloat = 14
    /// Everything the sidebar takes from the window's width while it shows.
    static let sidebarColumn: CGFloat = inset + sidebarWidth + gap
    /// The page's margins inside the main column: 26 over the title and 36
    /// either side, which the window's 16pt inset adds to on the right.
    static let pageTop: CGFloat = inset + 26
    static let pageSide: CGFloat = 36
    /// Fit SwiftUI's title line to the 40/1.05 box shared by the pages.
    static let titleOffset = (NXType.pageTitle * 1.05 - NX.lineHeight(NXType.pageTitle)) / 2
    /// The task pages start 80pt down, including the window's 16pt inset.
    static let taskPageTop = inset + 20 + 44
}

extension View {
    /// Fill ordinary windows, with the title and rows aligned. On very
    /// wide displays limit how far dates sit from their task names.
    func nxTaskPageWidth() -> some View {
        frame(minWidth: 0, maxWidth: 1280, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .top)
    }
}

/// A page-local search. Escape clears the text before leaving the field.
struct NXSearchWell: View {
    let prompt: String
    @Binding var query: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: NXGlyph.chip, weight: .medium))
                .foregroundStyle(NX.textSecondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.ink)
                .focused($focused)
                .onExitCommand {
                    if query.isEmpty { focused = false } else { query = "" }
                }
            if !query.isEmpty {
                Button {
                    query = ""
                    focused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: NXGlyph.chip))
                        .frame(width: 24, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(NXPressable(.well(8)))
                .foregroundStyle(NX.textSecondary)
                .help("Clear search")
                .accessibilityLabel("Clear search")
            }
        }
        .frame(height: 34)
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .background(NX.well, in: .capsule)
        .overlay {
            Capsule().strokeBorder(focused ? NX.ink(0.4) : .clear, lineWidth: 1)
                .animation(NXMotion.press, value: focused)
                .allowsHitTesting(false)
        }
        .contentShape(.capsule)
        .onTapGesture { focused = true }
    }
}

/// The ground: #EEECE9 with two faint white lights, top right and bottom
/// left, as every artboard draws it. Black, with fainter lights, in dark mode.
struct NXGround: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let strength = scheme == .dark ? 0.035 : 1.0
        NX.ground
            .overlay {
                GeometryReader { geo in
                    // radial-gradient(760px 560px at 90% 0%, rgba(255,255,255,.18), transparent 70%)
                    light(at: CGPoint(x: geo.size.width * 0.9, y: 0), size: CGSize(width: 760, height: 560), alpha: 0.18 * strength)
                    // radial-gradient(620px 500px at 0% 100%, rgba(255,255,255,.16), transparent 70%)
                    light(at: CGPoint(x: 0, y: geo.size.height), size: CGSize(width: 620, height: 500), alpha: 0.16 * strength)
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    /// An elliptical light `size` in radius, fading out by 70% of it.
    private func light(at centre: CGPoint, size: CGSize, alpha: Double) -> some View {
        RadialGradient(colors: [Color.white.opacity(alpha), Color.white.opacity(0)], center: .center,
                       startRadius: 0, endRadius: size.width * 0.7)
            .frame(width: size.width * 2, height: size.width * 2)
            .scaleEffect(x: 1, y: size.height / size.width)
            .position(centre)
            .allowsHitTesting(false)
    }
}

/// Glass, only on what floats (the toolbar, the date panel, toasts):
/// white at 66% over a blur, a 1pt white rim, an inner top highlight and the
/// raised shadow.
struct NXGlass: ViewModifier {
    var radius: CGFloat
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background {
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(NX.glassFill)
                // inset 0 1px 0 rgba(255,255,255,.9)
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(scheme == .dark ? 0.08 : 0.9), .clear],
                                                  startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.12)), lineWidth: 1)
                shape.strokeBorder(NX.glassRim, lineWidth: 1)
            }
            .compositingGroup()
            .shadow(color: NX.edgeShadow, radius: 1, y: 1)
            .shadow(color: NX.glassShadow, radius: 25, y: 20)
        }
    }
}

extension View {
    func nxGlass(radius: CGFloat) -> some View { modifier(NXGlass(radius: radius)) }
}

extension NX {
    /// The raised shadow under glass, `0 20px 50px rgba(30,30,60,.07)`.
    static let glassShadow = dynamicAlpha(light: (0x1E1E3C, 0.07), dark: (0x000000, 0.5))
}

/// A list's or Today's icon: a ring in its colour with a pie inside that
/// fills as its tasks are done, 16pt as the sidebar draws it.
struct NXProgressRing: View {
    @Environment(\.nextStyle) private var style
    var progress: Double
    var color: Color
    var size: CGFloat = 16

    var body: some View {
        // The canvas's rule for every ring, the app icon's too (the iPhone's
        // `OLProgressGlyph`): a 2pt stroke (8% of larger rings) inset by its
        // width, round a pie a stroke and a point inside its centre line.
        // At 16: r 6 round a pie of r 3; at 34, the list page's, r 14.3 round 10.6.
        let line: CGFloat = size <= 28 ? 2 : size * 0.08
        let radius = size / 2 - line
        let pie = max(0, radius - line - 1)
        ZStack {
            Circle()
                .stroke(color, lineWidth: line)
                .frame(width: radius * 2, height: radius * 2)
            NXPie(fraction: min(1, max(0, progress)))
                .fill(color)
                .frame(width: pie * 2, height: pie * 2)
                .animation(style.slides ? NXMotion.snappy : nil, value: progress)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A pie from twelve o'clock, clockwise.
nonisolated struct NXPie: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard fraction > 0 else { return path }
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        if fraction >= 1 { return Path(ellipseIn: rect) }
        path.move(to: centre)
        path.addArc(center: centre, radius: min(rect.width, rect.height) / 2, startAngle: .degrees(-90),
                    endAngle: .degrees(-90 + 360 * fraction), clockwise: false)
        path.closeSubpath()
        return path
    }
}

/// The canvas's quiet icon button: 32pt, radius 10, the bar's icon ink, a
/// hover well (120 ms) and the shared press to 0.96 (`NXPressable`).
struct NXIconButtonStyle: ButtonStyle {
    var size: CGFloat = 32
    var radius: CGFloat = 10
    var foreground: Color = NX.icon
    /// A well at rest, for a button that's on.
    var on = false

    func makeBody(configuration: Configuration) -> some View {
        IconBody(configuration: configuration, size: size, radius: radius, foreground: foreground, on: on)
    }

    private struct IconBody: View {
        let configuration: Configuration
        let size: CGFloat
        let radius: CGFloat
        let foreground: Color
        let on: Bool
        @State private var hovering = false

        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let pressed = configuration.isPressed
            let lit = (hovering && isEnabled) || pressed
            configuration.label
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(on ? NX.chosenFill : lit ? NX.hoverWell : .clear)
                        .animation(NXMotion.hover, value: lit)
                        .animation(NXMotion.fade, value: on)
                }
                .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .opacity(isEnabled ? 1 : 0.4)
                // The shared press: 0.96 over 100 ms.
                .nxPress(pressed)
                .onHover { hovering = $0 }
        }
    }
}

/// iCloud's state as the sidebar's footer shows it: a green cloud with a
/// tick once synced, a cloud with a slash while local only.
struct NXSyncGlyph: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        let state = env.sync.state
        let (symbol, color, label): (String, Color, String) = {
            #if DEBUG
            if env.sync.reviewSynced { return ("checkmark.icloud", NX.synced, "Synced") }
            #endif
            if env.sync.isOffline { return ("icloud.slash", NX.textSecondary, "Offline") }
            guard state.isEnabled else { return ("icloud.slash", NX.textTertiary, "Local only") }
            if state.hasProblem { return ("exclamationmark.icloud", NX.textSecondary, state.title) }
            switch state.account {
            case .available:
                return state.title == "Syncing with iCloud"
                    ? ("arrow.triangle.2.circlepath.icloud", NX.textSecondary, "Syncing")
                    : ("checkmark.icloud", NX.synced, "Synced")
            default:
                return ("icloud", NX.textTertiary, state.title)
            }
        }()
        Button { env.workbench.go(.settings) } label: {
            Image(systemName: symbol).font(.system(size: NXGlyph.bar, weight: .regular))
        }
        .buttonStyle(NXIconButtonStyle(foreground: color))
        .help(env.sync.isOffline ? ICloudSyncState.offlineLine
              : state.isEnabled ? "\(label) with iCloud" : "Local only: iCloud sync is off")
        .accessibilityLabel(label)
    }
}
