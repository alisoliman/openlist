//
//  PadWorkspaceTests.swift
//  OpenlistiOSTests
//

import CoreGraphics
import Foundation
import Testing
@testable import OpenlistiOS

/// The iPad's workspace (`Pad`): which windows keep the sidebar, and the
/// keys' row moving through a page's rows.
@MainActor
struct PadWorkspaceTests {
    /// The sidebar holds where the main column keeps a phone's measure
    /// beside it: an 11-inch and a 13-inch iPad either way round, and an
    /// iPad mini upright; a 13-inch iPad's Split View at half the width, and
    /// Slide Over, take the dock.
    @Test func theSidebarNeedsAPhonesMeasureBesideIt() {
        #expect(PadLayout.mainLeading == 314)
        for width: CGFloat in [744, 820, 834, 1032, 1180, 1194, 1376] {
            #expect(width >= PadLayout.leastWidth, "\(width) pt keeps the sidebar")
        }
        for width: CGFloat in [320, 375, 507, 683, 694] {
            #expect(width < PadLayout.leastWidth, "\(width) pt takes the dock")
        }
        // The + sits 30 pt in from the main column, which ends the window's
        // margin before the window does (`Pad`: right 30, bottom 28).
        #expect(PadLayout.plusTrailing == 48)
        #expect(PadLayout.plusBottom == 46)
    }

    /// The arrow keys go top to bottom through the rows on show, from the
    /// first (↓) or the last (↑), and stop at the ends; a row that goes
    /// (done, moved, trashed) leaves the keys on the one in its place.
    @Test func theKeysMoveThroughTheRowsOnShow() {
        let keys = PadKeys()
        let a = UUID(), b = UUID(), c = UUID()
        keys.report(c, frame: CGRect(x: 0, y: 300, width: 400, height: 52))
        keys.report(a, frame: CGRect(x: 0, y: 100, width: 400, height: 52))
        keys.report(b, frame: CGRect(x: 0, y: 200, width: 400, height: 52))
        #expect(keys.rows == [a, b, c])

        keys.move(1)
        #expect(keys.taskID == a)
        keys.move(-1)
        #expect(keys.taskID == a)
        keys.move(1)
        keys.move(1)
        keys.move(1)
        #expect(keys.taskID == c)
        keys.clear()
        keys.move(-1)
        #expect(keys.taskID == c)

        keys.move(-1)
        #expect(keys.taskID == b)
        keys.report(b, frame: nil)
        #expect(keys.taskID == c, "The row taking its place")
        keys.report(c, frame: nil)
        #expect(keys.taskID == a, "The last row left")
        // A row not drawn (no size) isn't one to stop on.
        keys.report(b, frame: .zero)
        #expect(keys.rows == [a])
    }
}
