//
//  OLShell.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - Selection wash

extension OL {
    /// An opaque well keeps the same contrast over a card and the ground.
    static let selectionWash = Pair.sunken.color
    static let selectedDeadline = OLColorPair(light: Pair.danger.increasedLight, dark: Pair.danger.dark).color
}

extension EnvironmentValues {
    @Entry var olRowSelected = false
}

/// Mixing a colour into another, as the list appearance sheet's shades do.
extension OLColorPair {
    /// `a` with `share` of `b` mixed through it, channel by channel.
    static func mix(_ a: UInt32, _ b: UInt32, _ share: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { result, shift in
            let x = Double((a >> UInt32(shift)) & 0xFF), y = Double((b >> UInt32(shift)) & 0xFF)
            return result | (UInt32((x * (1 - share) + y * share).rounded()) << UInt32(shift))
        }
    }
}
