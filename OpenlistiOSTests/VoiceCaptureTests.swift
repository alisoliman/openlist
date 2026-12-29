import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import OpenlistiOS

@MainActor
struct VoiceCaptureTests {
    @Test func voiceOutlineHonoursCorrections() async {
        let travel = UUID(), home = UUID()
        let vocabulary = SpokenCapture.Vocabulary(lists: [(travel, "Travel"), (home, "Home")])
        func cards(_ said: String) async -> [VoicePreview.Card] {
            let parts = SpokenCorrection.parts(of: said, vocabulary: vocabulary, reference: .now)
            let heard = await VoiceTaskInterpreter.reading(parts, groupSteps: VoicePreview.groupSteps) { words in
                // The model heard each step as another task.
                let tasks = words.components(separatedBy: "\n").flatMap { sentence -> [SpokenTask] in
                    let outline = SpokenOutline.read(sentence)
                    let titles = [outline?.title ?? sentence] + (outline?.steps ?? [])
                    return titles.flatMap { SpokenCapture.fallback($0, vocabulary: vocabulary, reference: .now) }
                }
                return VoiceTaskInterpreter.Result(tasks: tasks, usedIntelligence: true)
            }
            return VoicePreview().cards(transcript: said, heard: heard.tasks, lists: vocabulary.lists)
        }
        let kept = await cards("Plan trip: book flights, pack. Scratch that. Pay rent.")
        #expect(kept.map(\.title) == ["Pay rent"] && kept.first?.steps.isEmpty == true)
        let moved = await cards("Plan trip on my Travel list: book flights, pack. Move that to Home.")
        #expect(moved.first?.listID == home && moved.first?.steps.map(\.title) == ["Book flights", "Pack"])
        let later = await cards("Plan trip: book flights, pack. Pay rent. Scratch that.")
        #expect(later.map(\.title) == ["Plan trip"] && later.first?.steps.map(\.title) == ["Book flights", "Pack"])
    }

    @Test func removingOneDuplicateStepKeepsTheOther() throws {
        let said = "Morning round: water the plants, feed the cat, water the plants"
        var preview = VoicePreview()
        let first = try #require(preview.cards(transcript: said, heard: nil, lists: []).first?.steps.first)
        preview.removedSteps.insert(first)
        let heard = SpokenCapture.fallback(said, vocabulary: .init(), reference: .now)
        let reviewed = preview.cards(transcript: said, heard: heard, lists: [])
        #expect(reviewed.first?.steps.map(\.title) == ["Feed the cat", "Water the plants"])
    }

    @Test func voiceKeepsSeparateTasksAroundAnOutline() throws {
        let phone = try TestPhone(seeded: true)
        let reading = try #require(phone.list("Reading"))
        let vocabulary = SpokenCapture.Vocabulary(lists: [reading], labels: [])
        let said = "Buy oat milk. Tomorrow plan the trip on my Reading list: book flights, pack. Note that Lee is coming. Pay rent."
        let heard = ["Buy oat milk", "Tomorrow plan the trip on my Reading list", "Book flights", "Pack", "Pay rent"].flatMap {
            SpokenCapture.fallback($0, vocabulary: vocabulary, reference: phone.env.now)
        }
        var preview = VoicePreview()
        let cards = preview.cards(transcript: said, heard: heard, lists: vocabulary.lists)
        #expect(cards.map(\.title) == ["Buy oat milk", "Plan the trip", "Pay rent"])
        let saved = VoicePreview.save(cards, into: phone.store, destinationID: nil, undatedDay: nil)
        let trip = try #require(saved.tasks.first { $0.displayTitle == "Plan the trip" })
        #expect(saved.error == nil && saved.tasks.count == 3 && saved.steps == 2)
        #expect(trip.note == "Lee is coming" && trip.listID == reading.id)
        #expect(trip.dueDate == TaskWhen.tomorrow(now: phone.env.now).date)
        #expect(phone.task("Book flights")?.parentID == trip.id)
        #expect(saved.tasks.first?.dueDate == nil && saved.tasks.last?.note.isEmpty == true)

        preview.removedTasks.insert(try #require(heard.dropFirst().first).id)
        let remaining = preview.cards(transcript: said, heard: heard, lists: vocabulary.lists)
        #expect(remaining.map(\.title) == ["Buy oat milk", "Pay rent"])
    }

    @Test func aVoiceNoteBelongsToTheTaskJustBeforeIt() {
        let heard = ["Buy milk", "Water the plants"].flatMap {
            SpokenCapture.fallback($0, vocabulary: .init(), reference: .now)
        }
        let said = "Buy milk. Remind me to water the plants. Note that the fern is thirsty."
        let cards = VoicePreview().cards(transcript: said, heard: heard, lists: [])
        #expect(cards.map(\.title) == ["Buy milk", "Water the plants"])
        #expect(cards.first?.note == nil && cards.last?.note == "The fern is thirsty")
        #expect(SpokenOutline.read("Buy pens, note cards and tape") == nil)
        #expect(SpokenOutline.read("Buy supplies: pens, note cards, tape")?.steps == ["Pens", "Note cards", "Tape"])
    }

    @Test func dockTouchAndAccessibilityActionsAreDistinct() {
        let control = OLCaptureButton.CaptureControl()
        #expect(control.isAccessibilityElement)
        #expect(control.accessibilityTraits.contains(.button))
        var actions: [CapturePress.Action] = []
        control.perform = { actions.append($0) }
        control.sendActions(for: .touchDown)
        control.sendActions(for: .touchUpInside)
        #expect(actions == [.typed])
        #expect(control.accessibilityActivate())
        #expect(control.accessibilitySayTasks())
        #expect(actions == [.typed, .typed, .voice])
        control.sendActions(for: .touchDown)
        control.sendActions(for: .touchCancel)
        control.sendActions(for: .touchUpInside)
        #expect(actions == [.typed, .typed, .voice])
    }

    /// A slight tremble still means voice.
    @Test func aHoldLetGoInPlaceSaysTasks() {
        var press = CapturePress()
        press.begin()
        _ = press.recognizeHold(at: CGPoint(x: 10, y: 10))
        let moved = press.move(to: CGPoint(x: 14, y: 12))
        #expect(!moved)
        let ended = press.endHold()
        #expect(ended == .voice)
        #expect(!press.isPressed && !press.isLifted)
    }

    /// Crossing the drag threshold keeps the lift alive even after the
    /// touch leaves the control.
    @Test func aHoldMovedIsADrag() {
        var press = CapturePress()
        press.begin()
        _ = press.recognizeHold(at: CGPoint(x: 400, y: 900))
        _ = press.move(to: CGPoint(x: 400, y: 880))
        press.cancel()
        #expect(press.isLifted && press.isDragging)
        let ended = press.endHold()
        #expect(ended == nil)
        let tap = press.end(inside: true)
        #expect(tap == nil)
    }

    /// A lift that beat the hold's timer, after the hold's time with the
    /// finger in place, still says tasks, once.
    @Test func aLateHoldStillSaysTasks() {
        var press = CapturePress()
        press.begin()
        let late = press.end(inside: true, heldLongEnough: true)
        #expect(late == .voice)
        press.begin()
        let lifted = press.recognizeHold()
        #expect(lifted)
        let tap = press.end(inside: true, heldLongEnough: true)
        #expect(tap == nil)
        let ended = press.endHold()
        #expect(ended == .voice)
        press.begin()
        let outside = press.end(inside: false, heldLongEnough: true)
        #expect(outside == nil)
    }
}
