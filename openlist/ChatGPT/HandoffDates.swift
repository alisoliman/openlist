//
//  HandoffDates.swift
//  openlist
//

import SwiftUI

struct StayDates: View {
    @Binding var answer: HandoffFieldValue
    @Environment(\.dynamicTypeSize) private var type
    private var earliestEnd: Date? {
        answer.localDay(answer.start).flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) }
    }
    private var latestEnd: Date? {
        answer.localDay(answer.start).flatMap { Calendar.current.date(byAdding: .day, value: 365, to: $0) }
    }

    var body: some View {
        let layout = type >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 8) {
            layout {
                HandoffDayButton(label: "Check in", value: answer.localDay(answer.start), lower: Calendar.current.startOfDay(for: .now)) {
                    answer.arrive($0)
                }
                HandoffDayButton(label: "Check out", value: answer.localDay(answer.end), lower: earliestEnd, upper: latestEnd) {
                    answer.leave($0)
                }
                .disabled(answer.start == nil)
                .opacity(answer.start == nil ? 0.62 : 1)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    presets
                    Spacer(minLength: 0)
                    nights.fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    if !type.isAccessibilitySize { presets }
                    nights
                }
            }
        }
    }

    private var presets: some View {
        HStack(spacing: 6) {
            ForEach([1, 2, 3, 7], id: \.self) { count in
                let selected = answer.nights == count
                Button { answer.setNights(count) } label: {
                    Text("\(count)")
                        .font(HandoffStyle.label)
                        .monospacedDigit()
                        .foregroundStyle(selected ? HandoffStyle.inverse : HandoffStyle.ink)
                        .frame(minWidth: HandoffStyle.hit, minHeight: HandoffStyle.hit)
                        .background(selected ? HandoffStyle.ink : HandoffStyle.well, in: .circle)
                        .contentShape(.circle)
                }
                .handoffPress()
                .accessibilityLabel(count == 1 ? "1 night" : "\(count) nights")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("handoff.nights.\(count)")
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var nights: some View {
        let count = answer.nights ?? 0
        return Stepper(value: Binding(get: { count }, set: { value in
            if value > 0 { answer.setNights(value) }
            else { answer.nights = nil; answer.end = nil }
        }), in: 0...365) {
            Text(count == 0 ? "Nights" : count == 1 ? "1 night" : "\(count) nights")
                .font(HandoffStyle.label)
                .monospacedDigit()
        }
        .frame(minHeight: HandoffStyle.hit)
        .accessibilityLabel("Number of nights")
        .accessibilityValue(count == 0 ? "Choose" : String(count))
        .accessibilityIdentifier("handoff.nights")
    }
}

struct HandoffDayButton: View {
    let label: String
    let value: Date?
    var lower: Date?
    var upper: Date?
    let select: (Date) -> Void
    @State private var date = Date()
    @State private var open = false
    private var bounds: ClosedRange<Date> { (lower ?? .distantPast)...(upper ?? .distantFuture) }

    var body: some View {
        Button {
            date = min(max(value ?? Calendar.current.startOfDay(for: .now), bounds.lowerBound), bounds.upperBound)
            open = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "calendar").font(HandoffStyle.body).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(label).font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                    if let value {
                        Text(value, format: .dateTime.day().month(.abbreviated).year()).font(HandoffStyle.label)
                    } else {
                        Text("Choose date").font(HandoffStyle.label)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(minHeight: HandoffStyle.hit)
            .background(HandoffStyle.well, in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
        }
        .handoffPress()
        .accessibilityLabel(label)
        .accessibilityValue(value?.formatted(date: .long, time: .omitted) ?? "Choose date")
        .accessibilityIdentifier("handoff.date.\(label)")
        .popover(isPresented: $open) {
            VStack(spacing: 12) {
                DatePicker(label, selection: $date, in: bounds, displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.graphical)
                HStack {
                    Button { open = false } label: { Text("Cancel").handoffTarget() }
                        .handoffPress()
                    Spacer(minLength: 10)
                    Button {
                        select(date)
                        open = false
                    } label: {
                        Text("Use \(date, format: .dateTime.day().month(.abbreviated))")
                    }
                    .buttonStyle(HandoffPrimary())
                    .accessibilityIdentifier("handoff.date.confirm")
                }
            }
            .padding(16)
            #if os(iOS)
            .presentationDetents([.height(490), .large])
            #endif
        }
    }
}
