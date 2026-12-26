//
//  ListAppearanceSheet.swift
//  OpenlistiOS
//

import PhotosUI
import SwiftUI

/// A list's appearance (`PhoneListStyle`): its cover, in the list's colour
/// (or its own photo) with its mark and name in white, and a button to
/// change the photo; the eleven list colours, the picked one ringed; the ten
/// symbols, the picked one on a wash of the colour; then Move, Template and
/// Delete. A list is drawn as its progress ring until a symbol is picked,
/// which then takes the ring's place in the same colour; picking the symbol
/// on show again goes back to the ring (DESIGN.md, "List icons"). Each pick
/// shows at once, the cover cross-fading to it, as one step with Undo.
struct ListAppearanceSheet: View {
    let list: TaskList
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.olStyle) private var style
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiatesWithoutColor
    @Namespace private var picks
    @State private var choosesPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var confirmsDelete = false

    var body: some View {
        let hex = list.accent.hex
        let symbol = OLListSymbol(icon: list.icon)
        let progress = library.progress(of: list.id)
        OLFittedSheet {
            VStack(alignment: .leading, spacing: 0) {
                OLSheetTitle(list.displayTitle)
                    .lineLimit(2)
                    .padding(.top, 28)
                cover(hex: hex, symbol: symbol, progress: progress)
                    .padding(.top, 16)
                swatches
                    .padding(.top, 18)
                symbols(hex: hex, current: symbol)
                    .padding(.top, 18)
                actions
                    .padding(.top, 18)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
        .accessibilityIdentifier("appearance.scroll")
        .photosPicker(isPresented: $choosesPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in if let item { setCover(item) } }
        .confirmationDialog("Delete “\(list.displayTitle)”?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) {
                dismiss()
                let navigator = env.navigator
                if env.actions.trashList(list), navigator.topRoute == .list(list.id) { navigator.pop() }
            }
        } message: {
            Text("Its tasks go with it. They stay in Trash until you empty it.")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("List appearance")
        .accessibilityIdentifier("sheet.appearance")
    }

    // MARK: Cover

    /// How dark the shade over a cover photo is: white words over a white
    /// photo under it still read at 4.5:1 (`photoShadeHex`).
    static let photoShade = 0.58

    /// A white photo under `photoShade`, as the words are read over it at worst.
    static var photoShadeHex: UInt32 {
        let grey = UInt32((255 * (1 - photoShade)).rounded())
        return grey << 16 | grey << 8 | grey
    }

    /// The list's cover: its colour running into the next one's, or its
    /// photo under a shade, with its mark and name in white, always readable
    /// (`coverHexes`, `photoShade`), and the change-photo button. As tall as
    /// its words need, 96 pt at least: a photo fills it, cropped, and never
    /// makes it taller.
    private func cover(hex: UInt32, symbol: OLListSymbol?, progress: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let image = list.coverData.flatMap(UIImage.init(data:))
        let (from, to) = Self.coverHexes(list.accent)
        return ZStack(alignment: .bottomLeading) {
            HStack(spacing: 8) {
                OLListMark(symbol: symbol, hex: 0xFFFFFF, progress: progress, size: 20)
                    .id(symbol?.rawValue ?? "ring")
                    .transition(.opacity)
                Text(list.displayTitle)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Spacer(minLength: 8)
                coverButton(hasPhoto: image != nil)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .bottomLeading)
        // Behind, so the photo's own size never sizes the cover.
        .background {
            Group {
                if let image {
                    Color.clear
                        .overlay {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        }
                        .clipped()
                        .overlay(Color.black.opacity(Self.photoShade))
                } else {
                    LinearGradient(colors: [OLColorPair.color(from), OLColorPair.color(to)], startPoint: .topLeading,
                                   endPoint: .bottomTrailing)
                }
            }
            // A colour or photo changed cross-fades into the new one.
            .id("\(list.accent.rawValue)-\(list.coverFilename ?? "")")
            .transition(.opacity)
        }
        .clipShape(shape)
        .animation(style.fading(OLStyle.smooth), value: "\(list.accent.rawValue)\(list.icon)\(list.coverFilename ?? "")")
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(list.displayTitle), \(list.accent.title)\(symbol.map { ", \($0.title)" } ?? "")")
        .accessibilityIdentifier("appearance.cover")
    }

    /// The cover's two colours: the list's and the next one's in the
    /// swatches' order, each darkened only as far as white words on it need
    /// to read at 4.5:1 (Amber and Teal are light).
    static func coverHexes(_ accent: ListAccent) -> (UInt32, UInt32) {
        let all = ListAccent.allCases
        let next = all[(all.firstIndex(of: accent).map { $0 + 1 } ?? 0) % all.count]
        func readable(_ hex: UInt32) -> UInt32 {
            OLColorMath.readable(hex, darker: true, on: [0xFFFFFF], ratio: 4.5)
        }
        return (readable(accent.hex), readable(OLColorPair.mix(accent.hex, next.hex, 0.45)))
    }

    private func coverButton(hasPhoto: Bool) -> some View {
        Menu {
            Button(hasPhoto ? "Choose another photo" : "Choose a photo", systemImage: "photo") { choosesPhoto = true }
            if hasPhoto {
                Button("Remove the photo", systemImage: "xmark", role: .destructive, action: removeCover)
            }
        } label: {
            Image(systemName: "photo")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(.white.opacity(0.25), in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(OLPressStyle())
        .padding(-4)
        .accessibilityLabel("Change cover")
        .accessibilityIdentifier("appearance.changeCover")
    }

    // MARK: Colours

    /// The eleven colours, six to a row: the picked one ringed in its colour
    /// inside a white gap, the ring sliding to the next pick.
    private var swatches: some View {
        // Six to a row, the first and last on the sheet's edges and the rest
        // spread evenly between, as the canvas lays them out; the second
        // row's five in the first row's columns.
        let all = ListAccent.allCases
        return VStack(spacing: 10) {
            ForEach([Array(all.prefix(6)), Array(all.dropFirst(6))], id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<6, id: \.self) { index in
                        if index > 0 { Spacer(minLength: 0) }
                        if index < row.count { swatch(row[index]) } else { Color.clear.frame(width: 44, height: 44) }
                    }
                }
            }
        }
        .padding(.horizontal, -4)
        .olHaptic(.selection, trigger: list.accent)
    }

    private func swatch(_ accent: ListAccent) -> some View {
        let isOn = list.accent == accent
        return Button {
            withAnimation(style.fading(OLStyle.snappy)) { env.actions.setAppearance(accent: accent, for: list) }
        } label: {
            ZStack {
                if isOn {
                    Circle()
                        .strokeBorder(OLColorPair.color(accent.hex), lineWidth: 2)
                        .frame(width: 40, height: 40)
                        .matchedGeometryEffect(id: "ring", in: picks)
                }
                Circle()
                    .fill(OLColorPair.color(accent.hex))
                    .frame(width: 36, height: 36)
                    .overlay {
                        Circle().strokeBorder(OL.card, lineWidth: 3).opacity(isOn ? 1 : 0)
                    }
                    .overlay {
                        if isOn, differentiatesWithoutColor {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
            }
            .frame(width: 44, height: 44)
            .contentShape(.circle)
            .contentShape(.hoverEffect, .circle)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(accent.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("appearance.colour.\(accent.rawValue)")
    }

    // MARK: Symbols

    /// The ten symbols, five to a row on wells; the list's own on a wash of
    /// its colour, in its colour.
    private func symbols(hex: UInt32, current: OLListSymbol?) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
            ForEach(OLListSymbol.allCases) { option in
                let isOn = current == option
                let colour = OLColorPair.color(hex)
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                Button {
                    // The symbol on show again: back to the ring.
                    withAnimation(style.fading(OLStyle.snappy)) {
                        env.actions.setAppearance(icon: isOn ? OLListSymbol.ring : option.systemName, for: list)
                    }
                } label: {
                    Image(systemName: option.systemName)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(isOn ? colour : OL.ink)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background {
                            shape.fill(OL.sunken)
                            if isOn {
                                shape.fill(colour.opacity(0.15))
                                    .matchedGeometryEffect(id: "symbol", in: picks)
                            }
                        }
                        .contentShape(shape)
                        .contentShape(.hoverEffect, shape)
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel("\(option.title) icon")
                .accessibilityHint(isOn ? "Goes back to the ring" : "")
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("appearance.symbol.\(option.rawValue)")
            }
        }
        .olHaptic(.selection, trigger: list.icon)
    }

    // MARK: Move, Template, Delete

    private var actions: some View {
        // Side by side, or one above another where the words are too large.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { actionButtons }
            VStack(alignment: .leading, spacing: 8) { actionButtons }
        }
    }

    @ViewBuilder private var actionButtons: some View {
        Menu {
            Button("Top level", systemImage: "list.bullet") { move(under: nil) }
                .disabled(list.parentListID == nil)
            ForEach(destinations) { destination in
                Button(destination.displayTitle) { move(under: destination.id) }
                    .disabled(destination.id == list.parentListID)
            }
        } label: {
            Label("Move", systemImage: "folder")
                .labelStyle(OLPillLabelStyle())
        }
        .buttonStyle(.olPill(.well, height: 46, block: true))
        .accessibilityHint("Puts the list inside another")
        .accessibilityIdentifier("appearance.move")
        Menu {
            Button("New list from it", systemImage: "doc.on.doc") { useAsTemplate(keepingRepeats: false) }
            Button("New list from it, with its repeats", systemImage: "arrow.2.squarepath") {
                useAsTemplate(keepingRepeats: true)
            }
        } label: {
            Label("Template", systemImage: "doc.text")
                .labelStyle(OLPillLabelStyle())
        }
        .buttonStyle(.olPill(.well, height: 46, block: true))
        .accessibilityHint("Starts a new list from this one, with nothing done or dated")
        .accessibilityIdentifier("appearance.template")
        Button { confirmsDelete = true } label: {
            Image(systemName: "trash")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(OL.danger)
                .frame(width: 46, height: 46)
                .background(OL.Tint.dangerWash.color, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Delete list")
        .accessibilityIdentifier("appearance.delete")
    }

    /// The lists it can go inside: any other active list but those inside it.
    private var destinations: [TaskList] {
        let inside = Set(env.store.listHierarchy().subtree(of: list.id).map(\.id))
        return library.lists.filter { !$0.isSystemInbox && !inside.contains($0.id) && !$0.isEffectivelyArchived }
    }

    /// Puts the list inside `parent` (or at the top), one step with Undo.
    private func move(under parent: UUID?) {
        let store = env.store
        let list = list
        let name = parent.flatMap { store.list(id: $0)?.displayTitle }
        env.actions.perform(name.map { "Moved “\(list.displayTitle)” into \($0)" } ?? "Moved “\(list.displayTitle)” to the top",
                            icon: "folder", tone: .accent) { changes in
            Self.move(list, under: parent, store: store, undoManager: changes)
        } failure: {
            store.editorNotice ?? "Couldn’t move the list. Try again."
        }
    }

    /// Moves `list` under `parent`, registering the move back on `undoManager`
    /// (and the move again on its redo).
    @discardableResult
    static func move(_ list: TaskList, under parent: UUID?, store: Store, undoManager: UndoManager?) -> Bool {
        let previous = list.parentListID
        guard previous != parent, store.moveList(list, under: parent) else { return false }
        undoManager?.registerUndo(withTarget: store) { [weak undoManager] store in
            MainActor.assumeIsolated { _ = move(list, under: previous, store: store, undoManager: undoManager) }
        }
        return true
    }

    private func useAsTemplate(keepingRepeats: Bool) {
        do {
            let id = try env.store.copyList(list, mode: .template(keepingRecurrence: keepingRepeats))
            env.haptics.play(.success)
            dismiss()
            env.tray.show("Started a list from “\(list.displayTitle)”", icon: "doc.on.doc", tone: .accent, seconds: 4)
            env.navigator.open(.list(id))
        } catch {
            env.tray.show("Couldn’t copy the list. Try again.", icon: "exclamationmark.circle", tone: .danger, seconds: 5)
            env.haptics.play(.error)
        }
    }

    // MARK: Photo

    private func setCover(_ item: PhotosPickerItem) {
        Task {
            defer { photo = nil }
            guard let data = try? await item.loadTransferable(type: Data.self) else { return }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("cover-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: file) }
            let text = list.coverFilename == nil ? "Added the photo" : "Changed the photo"
            let changed = withAnimation(style.fading(OLStyle.smooth)) {
                env.actions.changeCover(of: list, text, failure: "Couldn’t use that photo. Choose another.") { store in
                    try data.write(to: file)
                    try store.setListCover(list, from: file)
                }
            }
            if changed { env.haptics.play(.success) }
        }
    }

    private func removeCover() {
        withAnimation(style.fading(OLStyle.smooth)) {
            _ = env.actions.changeCover(of: list, "Removed the photo", failure: "Couldn’t remove the photo. Try again.") {
                try $0.removeListCover(list)
            }
        }
    }
}

/// A pill's glyph and words, 8 pt apart.
struct OLPillLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.font(.system(size: 15, weight: .semibold))
            configuration.title
        }
    }
}
