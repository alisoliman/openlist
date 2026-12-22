//
//  OnDeviceModel.swift
//  openlist
//

import Foundation

/// How the app waits on the on-device model (`StepSuggester`,
/// `MeetingSummarizer`, `AskOpenlist`): no longer than it's worth waiting, and
/// not at all once the person has moved on.
@MainActor
enum OnDeviceModel {
    /// The result of `work`, or nil when it fails, takes longer than
    /// `seconds`, or the task waiting for it is cancelled (a sheet closed, a
    /// title retyped, a recording thrown away). Either way the model's work is
    /// cancelled too, so a stale request never holds up the next one.
    static func result<Value: Sendable>(within seconds: Double,
                                        _ work: sending @escaping @MainActor () async throws -> Value) async -> Value? {
        guard !Task.isCancelled else { return nil }
        let running = Task { @MainActor in try await work() }
        let deadline = Task { @MainActor in
            try await Task.sleep(for: .seconds(seconds))
            running.cancel()
        }
        defer { deadline.cancel() }
        let value = await withTaskCancellationHandler {
            try? await running.value
        } onCancel: {
            running.cancel()
        }
        // Moved on while the answer was coming: it's no longer wanted.
        return Task.isCancelled ? nil : value
    }
}
