//
//  CaptureDiscard.swift
//  OpenlistiOSUITests
//

import XCTest

extension XCUIApplication {
    /// Puts Capture away with a swipe down, as there's no Cancel to tap
    /// (`PhoneCapture`): empty, it closes; holding a draft, it asks first.
    /// The first swipe may only lower the keyboard; a second puts the sheet
    /// away, or asks.
    func swipeCaptureDown() {
        for _ in 0..<2 {
            let sheet = screen("screen.capture")
            guard sheet.exists, !buttons["Discard"].exists else { return }
            // From the sheet's top, over the field: the field itself would
            // take the drag as a selection.
            let top = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: -14))
            top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 420)))
            if buttons["Discard"].waitForExistence(timeout: 1.5) || !screen("screen.capture").waitForExistence(timeout: 0.5) {
                return
            }
        }
        // At the largest text sizes the sheet scrolls, and a drag can scroll
        // it instead: Esc puts it away as a swipe would.
        if screen("screen.capture").exists, !buttons["Discard"].exists {
            typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
        }
    }

    /// Cancels Capture holding a draft: swiping it away asks first, and
    /// Discard throws the draft away and closes the sheet.
    func discardCapture(file: StaticString = #filePath, line: UInt = #line) {
        swipeCaptureDown()
        let discard = buttons["Discard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5), "Swiping away didn’t ask before discarding", file: file, line: line)
        discard.tap()
        waitForScreenToClose("screen.capture", file: file, line: line)
    }
}
