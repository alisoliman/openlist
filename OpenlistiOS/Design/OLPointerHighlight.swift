import SwiftUI

/// Keep the pointer wash on the visible shape. The system highlight can
/// otherwise follow a button's padded, rectangular hit target on iPad.
private struct OLPointerHighlight<Outline: Shape>: ViewModifier {
    let outline: Outline
    let inset: CGFloat
    let edges: Edge.Set
    let color: Color
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .buttonStyle(OLPressStyle(hover: nil))
            .onHover { hovering = $0 }
            .overlay {
                outline.fill(color)
                    .padding(edges, inset)
                    .opacity(isEnabled && hovering ? 1 : 0)
                    .animation(OLStyle.press, value: hovering)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

extension View {
    /// The usual press, with the pointer highlight inset to the visible glyph or pill.
    func olShapeButton(_ outline: some Shape, inset: CGFloat = 0, edges: Edge.Set = .all,
                       color: Color = OL.Tint.wellStrong.color) -> some View {
        modifier(OLPointerHighlight(outline: outline, inset: inset, edges: edges, color: color))
    }
}
