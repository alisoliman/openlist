import Foundation

@MainActor
func runPhoneCaptureEntryChecks() {
    let navigator = PhoneNavigator()
    let typed = CaptureRequest(listID: UUID(), dueToday: true)
    navigator.open(.capture(typed))
    navigator.open(.capture(CaptureRequest()))
    check(navigator.sheet == .capture(typed) && navigator.captureListenRequestID == nil,
          "Repeated typed capture preserves the sheet without requesting voice")
    navigator.open(.capture(CaptureRequest(listens: true)))
    check(navigator.sheet == .capture(typed), "A new voice request cannot replace an existing phone draft or its destination")
    check(navigator.captureListenRequestID == typed.id, "Over a draft, the draft's own Capture listens")
    navigator.captureListenRequestID = nil
    navigator.open(.capture(CaptureRequest(listens: true)))
    check(navigator.captureListenRequestID == typed.id, "A later request can be consumed independently")
    navigator.dismissSheet()
    check(navigator.captureListenRequestID == nil, "Dismissing the draft clears the pending request")
    let voice = CaptureRequest(listens: true)
    navigator.open(.capture(voice))
    check(navigator.voice == voice && navigator.sheet == nil, "A fresh voice request opens voice's own page (PhoneVoice)")
    navigator.voice = nil
    navigator.open(.capture(typed))
    check(navigator.sheet == .capture(typed), "A fresh typed draft still opens normally after voice")
}
