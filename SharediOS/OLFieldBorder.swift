import SwiftUI

extension View {
    /// A quiet field edge becomes a two-point lavender outline outside the field on focus.
    func olFieldBorder(focused: Bool, radius: CGFloat = 6) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: radius + (focused ? 4 : 0))
                .strokeBorder(focused ? OL.accentRing : OL.line, lineWidth: focused ? 2 : 1)
                .padding(focused ? -4 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
