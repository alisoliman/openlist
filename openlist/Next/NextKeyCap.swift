//
//  NextKeyCap.swift
//  openlist
//
//  The 2030 key cap, as MacInbox, MacCommand and MacCapture draw it:
//  11/600 in the bar's icon ink on a 7% well, 5pt corners, at least as wide
//  as it's tall. It can press, as the Inbox's legend does with each key.
//

import SwiftUI

struct NXCap: View {
    @Environment(\.nextStyle) private var style
    let text: String
    /// 18pt in the Inbox, 20pt in ⌘K and capture.
    var height: CGFloat = 18
    /// On an ink button, in its own ink at 18%.
    var onInk = false
    /// Pressed: darker and a little smaller, for a moment.
    var pressed = false

    init(_ text: String, height: CGFloat = 18, onInk: Bool = false, pressed: Bool = false) {
        self.text = text
        self.height = height
        self.onInk = onInk
        self.pressed = pressed
    }

    var body: some View {
        Text(text)
            .font(.system(size: NXType.caption, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(onInk ? NX.onPrimary : NX.icon)
            .padding(.horizontal, height > 18 ? 6 : 5)
            .frame(minWidth: height, minHeight: height)
            .background(onInk ? NX.onPrimary.opacity(0.18) : NX.ink(pressed ? 0.18 : 0.07),
                        in: RoundedRectangle(cornerRadius: height > 18 ? 6 : 5, style: .continuous))
            .scaleEffect(pressed && style.slides ? 0.88 : 1)
            .fixedSize()
            .accessibilityHidden(true)
    }
}
