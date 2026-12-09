//
//  SayTasksControl.swift
//  OpenlistWidget
//

import AppIntents
import SwiftUI
import WidgetKit

/// Say tasks (`Widgets` artboard): the mic, for Control Center and the menu
/// bar, and on the iPhone the Lock Screen and the Action button. It opens
/// capture listening for tasks to be said, Quick capture's on the Mac and New
/// task on the iPhone, and while the app listens it says so: the waveform
/// and "Listening" in place of the mic.
struct SayTasksControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKind.sayTasks, provider: SayTasksListening()) { listening in
            ControlWidgetButton(action: OpenURLIntent(WidgetLink.captureVoice.url)) {
                Label(listening ? "Listening" : "Say tasks", systemImage: listening ? "waveform" : "mic")
            } actionLabel: { isActive in
                if isActive { Label("Listening", systemImage: "waveform") }
            }
            .tint(.primary)
        }
        .displayName("Say tasks")
        .description("Opens Openlist listening for tasks to add.")
    }
}

/// Whether the app is listening, as it last said (`SayTasksState`).
nonisolated struct SayTasksListening: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
        SayTasksState.isListening()
    }
}
