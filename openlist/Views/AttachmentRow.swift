import AppKit
import SwiftData
import SwiftUI

/// A file kept with a task, as the details card draws it (MacTask): a 52pt
/// card on a faint well, radius 14, with its 36pt thumbnail, its name and
/// its size. A click opens it; Remove is under the pointer and in its menu;
/// the last card carries "Attach a file".
struct AttachmentRow: View {
    let attachment: Attachment
    /// The paperclip that attaches another file, on the last card.
    var attaches: (() -> Void)?
    let onDelete: () -> Void

    @Environment(AppEnvironment.self) private var env
    @Environment(\.displayScale) private var displayScale
    @State private var isHovering = false
    /// Tab has landed on Remove, which shows as it does under the pointer.
    @FocusState private var removeFocused: Bool
    /// An image's thumbnail, decoded off the main thread for the file and
    /// size in `key`; nil when it couldn't be read.
    @State private var thumbnail: (key: String, image: NSImage?)?

    var body: some View {
        if attachment.modelContext != nil, !attachment.isDeleted {
            liveContent
        }
    }

    /// The thumbnail's longest side, in pixels: enough to fill its 36pt
    /// square from an image up to three times as wide as it's tall.
    private var thumbnailPixels: Int { Int((36 * 3 * displayScale).rounded(.up)) }

    private var thumbnailKey: String? {
        attachment.isImage ? "\(attachment.filename)@\(thumbnailPixels)" : nil
    }

    /// The thumbnail drawn: decoded already for this key, or kept from
    /// before, so hovering, or the task opening again, decodes nothing.
    private var thumbnailImage: NSImage? {
        guard attachment.isImage else { return nil }
        if let thumbnail, thumbnail.key == thumbnailKey { return thumbnail.image }
        return MediaStore.shared.cachedThumbnail(named: attachment.filename, maxPixelSize: thumbnailPixels)
    }

    private var liveContent: some View {
        HStack(spacing: 12) {
            // The file itself opens it: a button, so Tab reaches it with
            // Keyboard navigation on and VoiceOver names it.
            Button(action: openAttachment) {
                HStack(spacing: 12) {
                    thumbnailTile
                    VStack(alignment: .leading, spacing: 1) {
                        Text(attachment.displayName)
                            .font(.system(size: NXType.subhead, weight: .medium))
                            .foregroundStyle(NX.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(attachment.formattedSize)
                            .font(.system(size: NXType.callout))
                            .foregroundStyle(NX.textSecondary)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(NXPressable())
            .help("Open")
            .accessibilityLabel("\(attachment.displayName), \(attachment.formattedSize)")
            .accessibilityHint("Opens the file")

            // Under the pointer, or once Tab lands on it; always there for
            // Tab and VoiceOver.
            Button("Remove Attachment", systemImage: "xmark", action: onDelete)
                .labelStyle(.iconOnly)
                .buttonStyle(NXPanelButtonStyle(kind: .quiet, size: .icon))
                .focused($removeFocused)
                .opacity(isHovering || removeFocused ? 1 : 0)
                .help("Remove from task")
                .accessibilityLabel("Remove \(attachment.displayName) from task")
            if let attaches {
                Button(action: attaches) {
                    Image(systemName: "paperclip").font(.system(size: NXGlyph.bar, weight: .medium))
                        .foregroundStyle(NX.icon)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NXPressable(.well(10)))
                .help("Attach a file")
                .accessibilityLabel("Attach a file")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .background(NX.ink(isHovering ? 0.06 : 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(NXMotion.hover, value: isHovering)
        .animation(NXMotion.hover, value: removeFocused)
        .onHover { isHovering = $0 }
        .contextMenu {
            Button("Open", action: openAttachment)
            Button("Remove from Task", role: .destructive, action: onDelete)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(attachment.displayName), \(attachment.formattedSize)")
        .accessibilityAction(named: "Open", openAttachment)
        .accessibilityAction(named: "Remove from task", onDelete)
        .task(id: thumbnailKey) { await loadThumbnail() }
    }

    /// The 36pt thumbnail: a picture's own, or the file's kind on the
    /// design's dark tile.
    @ViewBuilder private var thumbnailTile: some View {
        let tile = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Group {
            if let image = thumbnailImage {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if attachment.isImage, thumbnail?.key != thumbnailKey {
                // The thumbnail's square while it's decoded.
                tile.fill(NX.ink(0.06))
            } else {
                tile.fill(LinearGradient(colors: [Color(hex: 0x2B2D35), Color(hex: 0x6B6E76)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        Image(systemName: "doc")
                            .font(.system(size: NXGlyph.row, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                    }
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(tile)
        .accessibilityHidden(true)
    }

    /// Decodes an image's thumbnail at the size it's drawn, off the main thread.
    private func loadThumbnail() async {
        guard let key = thumbnailKey else { return }
        let filename = attachment.filename, pixels = thumbnailPixels
        if let image = MediaStore.shared.cachedThumbnail(named: filename, maxPixelSize: pixels) {
            thumbnail = (key, image)
            return
        }
        let data = attachment.contentData
        let image = await Task.detached(priority: .userInitiated) {
            MediaStore.shared.thumbnail(named: filename, data: data, maxPixelSize: pixels)
        }.value
        guard !Task.isCancelled else { return }
        thumbnail = (key, image)
    }

    /// A file that won't open says so in the window's notice.
    private func openAttachment() {
        guard attachment.modelContext != nil, !attachment.isDeleted else { return }
        let failure = "“\(attachment.displayName)” could not be opened."
        do {
            if !NSWorkspace.shared.open(try attachment.fileURL()) { env.store.actionError = failure }
        } catch {
            env.store.actionError = "\(failure) \(error.localizedDescription)"
        }
    }
}
