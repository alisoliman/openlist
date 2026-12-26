//
//  ShareViewController.swift
//  OpenlistiOSShare
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The Share sheet's Add to Openlist (`PhoneShare`): a card on the sheet iOS
/// gives a share extension (always a page sheet). What was shared becomes the task,
/// a page as "Read: <its title>", to edit; its address shows under it and
/// stays with the task as where it came from. The list and day chips change
/// where it goes (Inbox and Someday until changed). Add leaves it for the
/// app, which files it the next time it comes forward; the extension never
/// opens the library itself, and offers the lists the app last published
/// for its widgets.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override init(nibName: String?, bundle: Bundle?) {
        super.init(nibName: nibName, bundle: bundle)
        // Asked for as drawn, over the app that shared; iOS keeps a share
        // extension on a sheet of its own all the same.
        modalPresentationStyle = .overFullScreen
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        modalPresentationStyle = .overFullScreen
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let host = UIHostingController(rootView: ShareCaptureView(model: model, cancel: { [weak self] in self?.cancel() },
                                                                  add: { [weak self] in self?.add() }))
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)
        model.lists = ShareModel.publishedLists()
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        Task { await model.load(items) }
    }

    private func add() {
        do {
            try SharedCaptures.append([model.capture()])
            extensionContext?.completeRequest(returningItems: nil)
        } catch {
            model.failure = error is SharedCaptures.Unavailable ? error.localizedDescription
                : "Couldn’t add it. Try again."
        }
    }

    private func cancel() {
        extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
    }
}

/// What the Share sheet was given, read once, and where it's to go.
@Observable
final class ShareModel {
    /// The task's words: "Read: <page title>" for a page.
    var title = ""
    /// The web page shared and its title, kept as the task's source.
    private(set) var link: URL?
    private(set) var pageTitle: String?
    /// The list it goes to, nil for the Inbox.
    var listID: UUID?
    var day: SharedCapture.Day = .someday
    /// The lists to choose from, the Inbox first, as the app last published
    /// them for its widgets; none in a build that can't reach them.
    var lists: [WidgetSnapshot.ListSummary] = []
    var failure: String?
    var isLoading = true

    /// The list chosen, nil for the Inbox.
    var list: WidgetSnapshot.ListSummary? { listID.flatMap { id in lists.first { $0.id == id && !$0.isInbox } } }

    /// Something to add: words, or a page that goes by its address.
    var canAdd: Bool { !isLoading && (!title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || link != nil) }

    /// The lists the app published to the App Group, Inbox first.
    static func publishedLists() -> [WidgetSnapshot.ListSummary] {
        let lists = WidgetSnapshotStore.read()?.lists ?? []
        return lists.filter(\.isInbox) + lists.filter { !$0.isInbox }
    }

    func capture() -> SharedCapture {
        SharedCapture(text: title.trimmingCharacters(in: .whitespacesAndNewlines), url: link, pageTitle: pageTitle,
                      listID: list?.id, day: day)
    }

    func load(_ items: [NSExtensionItem]) async {
        var words = items.compactMap { $0.attributedContentText?.string ?? $0.attributedTitle?.string }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
        var link: URL?
        for provider in items.flatMap({ $0.attachments ?? [] }) {
            if link == nil, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               let url = await Self.load(URL.self, from: provider), !url.isFileURL {
                link = url
            } else if words.isEmpty, provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                      let text = await Self.load(String.self, from: provider) {
                words = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        // Text that is itself a web address is the page, the title left to write.
        if link == nil, let address = URL(string: words), ["http", "https"].contains(address.scheme?.lowercased() ?? ""),
           !words.contains(where: \.isWhitespace) {
            link = address
            words = ""
        }
        if words == link?.absoluteString { words = "" }
        pageTitle = items.compactMap { $0.attributedTitle?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? (link != nil && !words.isEmpty ? words : nil)
        self.link = link
        // A slow app can hand the item over after a title has been typed.
        if title.isEmpty { title = SharedCapture.title(words: words, pageTitle: pageTitle, hasLink: link != nil) }
        isLoading = false
    }

    /// One of the provider's items as `type`, or nil when it hasn't one.
    private static func load<Item: _ObjectiveCBridgeable & Sendable>(_ type: Item.Type, from provider: NSItemProvider) async -> Item?
    where Item._ObjectiveCType: NSItemProviderReading {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: type) { item, _ in continuation.resume(returning: item) }
        }
    }
}

/// The card (`PhoneShare`): Openlist's glyph, "Add to Openlist" and ×; the
/// task in 20 pt semibold to edit; the page's address in a well with the
/// link glyph; the list and day chips; and the ink Add. It rises from the
/// bottom of the sheet as it opens.
struct ShareCaptureView: View {
    @Bindable var model: ShareModel
    let cancel: () -> Void
    let add: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var shown = false

    var body: some View {
        ZStack(alignment: .bottom) {
            // The sheet behind the card, dimmed; a tap there puts the card away.
            OL.Tint.scrim.color
                .ignoresSafeArea()
                .opacity(shown ? 1 : 0)
                .onTapGesture(perform: cancel)
                .accessibilityHidden(true)
            ScrollView {
                card
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.bottom, for: .alignment)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .frame(maxWidth: 560)
            .offset(y: shown || reduceMotion ? 0 : 420)
            .opacity(shown ? 1 : 0)
        }
        .preferredColorScheme(MobileAppearance.preferredScheme)
        .tint(OL.ink)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.18) : .smooth(duration: 0.35)) { shown = true }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ShareAppGlyph()
                Text("Add to Openlist")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OL.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button(action: cancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(OL.icon)
                        .frame(width: 32, height: 32)
                        .background(OL.sunken, in: .circle)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(SharePress())
                .padding(-6)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Cancel")
                .accessibilityIdentifier("share.cancel")
            }
            TextField("New task", text: $model.title, prompt: Text("New task").foregroundStyle(OL.muted),
                      axis: .vertical)
                .font(.title3.weight(.semibold))
                .tracking(-0.2)
                .lineSpacing(3)
                .foregroundStyle(OL.ink)
                .lineLimit(1...5)
                .padding(.top, 18)
                .accessibilityLabel("Task")
                .accessibilityIdentifier("share.title")
            if let link = model.link {
                HStack(spacing: 10) {
                    Image(systemName: "link")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(OL.muted)
                    Text(Self.address(link))
                        .font(.footnote)
                        .foregroundStyle(OL.mutedStrong)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Self.field, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.top, 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Link")
                .accessibilityValue(link.absoluteString)
                .accessibilityIdentifier("share.link")
            }
            ShareChips(model: model)
                .padding(.top, 12)
            if let failure = model.failure {
                Label(failure, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(OL.danger)
                    .padding(.top, 12)
                    .accessibilityIdentifier("share.failure")
            }
            Button(action: add) {
                Text("Add")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(model.canAdd ? OL.onAccent : OL.muted)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(model.canAdd ? OL.accent : OL.sunken, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(SharePress())
            .disabled(!model.canAdd)
            .keyboardShortcut(.return, modifiers: .command)
            .padding(.top, 18)
            .accessibilityIdentifier("share.add")
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 18)
        .background(OL.card, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .padding(8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Add to Openlist")
        .accessibilityAddTraits(.isModal)
    }

    /// The page's address without its scheme, as the artboard shows it.
    static func address(_ url: URL) -> String {
        var text = url.absoluteString
        for scheme in ["https://", "http://"] where text.hasPrefix(scheme) { text.removeFirst(scheme.count) }
        if text.hasPrefix("www.") { text.removeFirst(4) }
        return text.hasSuffix("/") ? String(text.dropLast()) : text
    }

    /// The address's well, a step fainter than the chips'.
    static let field = OLTint(light: 0x111214, 0.04, dark: 0xFFFFFF, 0.06, increased: 0.08, 0.12).color
}

/// Where the task goes: the list (the Inbox until changed) and the day
/// (Someday until changed), each a chip that opens its choices; a choice
/// made cross-fades into the chip.
private struct ShareChips: View {
    @Bindable var model: ShareModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The chips' 13 pt glyphs, growing with their words.
    @ScaledMetric(relativeTo: .footnote) private var glyphSize: CGFloat = 13

    var body: some View {
        let list = model.list
        // At the largest sizes they stack, rather than run off the card.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { chips(list) }
            VStack(alignment: .leading, spacing: 8) { chips(list) }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.18) : .snappy(duration: 0.3), value: "\(model.listID?.uuidString ?? "")\(model.day)")
        .sensoryFeedback(.selection, trigger: "\(model.listID?.uuidString ?? "")\(model.day)")
    }

    @ViewBuilder private func chips(_ list: WidgetSnapshot.ListSummary?) -> some View {
        Menu {
            Picker("List", selection: $model.listID) {
                Label("Inbox", systemImage: "tray").tag(UUID?.none)
                ForEach(model.lists.filter { !$0.isInbox }) { list in
                    Text(list.path).tag(UUID?.some(list.id))
                }
            }
        } label: {
            chip(list?.title ?? "Inbox") {
                if let list {
                    Circle()
                        .stroke(OLColorPair.color(list.accentHex), lineWidth: 1.6)
                        .padding(1)
                } else {
                    Image(systemName: "tray")
                }
            }
        }
        .buttonStyle(SharePress())
        .accessibilityLabel("List")
        .accessibilityValue(list?.path ?? "Inbox")
        .accessibilityIdentifier("share.list")
        Menu {
            Picker("Day", selection: $model.day) {
                ForEach(SharedCapture.Day.allCases, id: \.self) { day in
                    Label(day.title, systemImage: day.symbol).tag(day)
                }
            }
        } label: {
            chip(model.day.title) { Image(systemName: model.day.symbol) }
        }
        .buttonStyle(SharePress())
        .accessibilityLabel("Day")
        .accessibilityValue(model.day.title)
        .accessibilityIdentifier("share.day")
    }

    /// A compact chip on the well, its glyph before its word, in a 44 pt target.
    private func chip(_ title: String, @ViewBuilder glyph: () -> some View) -> some View {
        HStack(spacing: 6) {
            glyph()
                .font(.caption.weight(.medium))
                .frame(width: glyphSize, height: glyphSize)
            Text(title)
                .font(.footnote.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .contentTransition(.opacity)
            Image(systemName: "chevron.down")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(OL.muted)
                .accessibilityHidden(true)
        }
        .foregroundStyle(OL.ink)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(minHeight: 34)
        .background(OL.sunken, in: .rect(cornerRadius: 17, style: .continuous))
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

/// Openlist's mark on its tile, as the Home Screen shows it: the Today ring
/// about two thirds full, in ink on paper.
private struct ShareAppGlyph: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // The icon's light appearance, or its dark one: light ink on black.
        let dark = scheme == .dark
        let ink = OLColorPair.color(dark ? 0xF4F4F6 : 0x111214)
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            context.stroke(Path(ellipseIn: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12)),
                           with: .color(ink), lineWidth: 1.5)
            var pie = Path()
            pie.move(to: center)
            pie.addArc(center: center, radius: 3.5, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * 0.62),
                       clockwise: false)
            pie.closeSubpath()
            context.fill(pie, with: .color(ink))
        }
        .frame(width: 15, height: 15)
        .frame(width: 28, height: 28)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(LinearGradient(colors: dark ? [OLColorPair.color(0x1C1D20), .black] : [.white, OLColorPair.color(0xECEAE6)],
                                     startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.black.opacity(0.06)))
        }
        .accessibilityHidden(true)
    }
}

/// The app's one press (`OLPressStyle`, which the extension doesn't
/// build): 0.96 over 100 ms and back, only the lightening under Reduce
/// Motion; disabled, it dims.
private struct SharePress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.6)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
