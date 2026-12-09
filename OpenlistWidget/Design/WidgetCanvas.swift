//
//  WidgetCanvas.swift
//  OpenlistWidget
//

import SwiftUI
import WidgetKit

/// Sizes and margins, as the `Widgets` artboard draws them.
nonisolated enum WidgetMetrics {
    /// The artboard's corner, for the render harness; the system rounds
    /// real widgets itself.
    static let cornerRadius: CGFloat = 26

    /// Every kind draws its own margins (configurations use
    /// `.contentMarginsDisabled()`), so layouts match the artboard to the
    /// point: 16 round a small widget, 16 by 18 round a medium one, 18 round
    /// a large one.
    static func insets(for family: WidgetFamily) -> EdgeInsets {
        switch family {
        case .systemSmall: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        case .systemMedium: EdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)
        default: EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18)
        }
    }

    /// The artboard's widget sizes: an iPhone Pro Max's, and the render
    /// harness's.
    static func size(for family: WidgetFamily) -> CGSize {
        switch family {
        case .systemSmall: CGSize(width: 170, height: 170)
        case .systemMedium: CGSize(width: 364, height: 170)
        case .systemLarge: CGSize(width: 364, height: 382)
        case .systemExtraLarge: CGSize(width: 734, height: 382)
        default: CGSize(width: 170, height: 170)
        }
    }

    /// The sizes macOS 27's widget host (chronod) logs on a current Mac:
    /// small 164, medium 344 × 164 and large 344 × 344. Extra large is two
    /// mediums and the gap between them, 704 × 344. Up to 38 points smaller
    /// than the artboard's, so the render harness draws both.
    static func measuredSize(for family: WidgetFamily) -> CGSize {
        switch family {
        case .systemSmall: CGSize(width: 164, height: 164)
        case .systemMedium: CGSize(width: 344, height: 164)
        case .systemLarge: CGSize(width: 344, height: 344)
        case .systemExtraLarge: CGSize(width: 704, height: 344)
        default: CGSize(width: 164, height: 164)
        }
    }
}

/// Applies a widget's margins and hands its style to the shared parts. Used
/// by `WidgetEntryView` and by the render harness, so both lay out alike.
struct WidgetCanvas<Content: View>: View {
    let family: WidgetFamily
    let style: WidgetStyle
    private let content: Content

    init(family: WidgetFamily, style: WidgetStyle, @ViewBuilder content: () -> Content) {
        self.family = family
        self.style = style
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(WidgetMetrics.insets(for: family))
            .foregroundStyle(style.ink)
            .environment(\.widgetStyle, style)
            // Words grow with the text size up to what the layouts hold.
            .dynamicTypeSize(...WidgetType.largest)
    }
}

/// The entry view every Home Screen and desktop kind uses.
///
/// WidgetKit's family, rendering mode and background visibility only exist in
/// its environment, and are read-only there. Reading them once here and
/// passing `family` and `style` on explicitly lets the render harness draw
/// every family and mode by calling the same widget views directly.
struct WidgetEntryView<Content: View>: View {
    let entry: SnapshotEntry
    private let content: (WidgetFamily, WidgetStyle) -> Content
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.colorSchemeContrast) private var contrast

    init(entry: SnapshotEntry, @ViewBuilder content: @escaping (WidgetFamily, WidgetStyle) -> Content) {
        self.entry = entry
        self.content = content
    }

    var body: some View {
        let style = WidgetStyle(colorScheme: colorScheme, renderingMode: renderingMode, showsBackground: showsBackground,
                                snapshot: entry.snapshot, contrast: contrast)
        WidgetCanvas(family: family, style: style) {
            content(family, style)
        }
        .containerBackground(style.bg, for: .widget)
    }
}

/// A kind with Lock Screen families as well: those draw `lock`, on the Lock
/// Screen's own vibrant ground, and the rest the Home Screen and desktop's
/// `WidgetEntryView`.
struct FamilyEntryView<Home: View, Lock: View>: View {
    let entry: SnapshotEntry
    private let home: (WidgetFamily, WidgetStyle) -> Home
    private let lock: (WidgetFamily) -> Lock
    @Environment(\.widgetFamily) private var family

    init(entry: SnapshotEntry, @ViewBuilder home: @escaping (WidgetFamily, WidgetStyle) -> Home,
         @ViewBuilder lock: @escaping (WidgetFamily) -> Lock) {
        self.entry = entry
        self.home = home
        self.lock = lock
    }

    var body: some View {
        if family.isAccessory {
            lock(family)
        } else {
            WidgetEntryView(entry: entry, content: home)
        }
    }
}

extension WidgetFamily {
    /// The Lock Screen's (and the watch's) families.
    var isAccessory: Bool {
        switch self {
        case .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge: false
        default: true
        }
    }
}
