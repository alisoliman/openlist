//
//  HandoffDates.swift
//  openlist
//

import SwiftUI

struct StayDates: View {
    @Binding var answer: HandoffFieldValue
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.calendar) private var calendar
    private var earliestEnd: Date? {
        answer.localDay(answer.start, in: calendar).flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
    }
    private var latestEnd: Date? {
        answer.localDay(answer.start, in: calendar).flatMap { calendar.date(byAdding: .day, value: 365, to: $0) }
    }

    var body: some View {
        let layout = type >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 8) {
            layout {
                HandoffDayButton(label: "Check in", value: answer.localDay(answer.start, in: calendar), lower: calendar.startOfDay(for: .now)) {
                    answer.arrive($0, calendar: calendar)
                }
                HandoffDayButton(label: "Check out", value: answer.localDay(answer.end, in: calendar), lower: earliestEnd, upper: latestEnd) {
                    answer.leave($0, calendar: calendar)
                }
                .disabled(answer.start == nil)
                .opacity(answer.start == nil ? 0.62 : 1)
            }
            ViewThatFits(in: .horizontal) {
                duration([1, 2, 3, 7])
                duration([1, 2, 3])
                nights
            }
        }
    }

    private func duration(_ choices: [Int]) -> some View {
        HStack(spacing: 6) {
            ForEach(choices, id: \.self) { count in
                let selected = answer.nights == count
                Button { answer.setNights(count, calendar: calendar) } label: {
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
            Spacer(minLength: 4)
            nights.fixedSize()
        }
    }

    private var nights: some View {
        let count = answer.nights ?? 0
        return HandoffCounter(label: "Number of nights", value: Binding(get: { answer.nights ?? 0 }, set: { value in
            if value > 0 { answer.setNights(value, calendar: calendar) }
            else { answer.nights = nil; answer.end = nil }
        }), range: 0...365, display: count == 0 ? "Nights" : count == 1 ? "1 night" : "\(count) nights")
        .accessibilityIdentifier("handoff.nights")
    }
}

struct HandoffDayButton: View {
    let label: String
    let value: Date?
    var lower: Date?
    var upper: Date?
    let select: (Date) -> Void
    @Environment(\.calendar) private var calendar
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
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
        #if os(macOS)
        .popover(isPresented: $open) { picker }
        #else
        .sheet(isPresented: $open) { picker }
        #endif
    }

    private var picker: some View {
        let day = CalendarMonthGrid.clampedDay(value ?? .now, earliest: lower, latest: upper, calendar: calendar)
        return HandoffDatePicker(label: label, date: day, earliest: lower, latest: upper, select: select)
    }
}

/// Browsing or cancelling a sheet should never change the stay, even when
/// moving check-in would also change check-out.
struct HandoffDatePicker: View {
    let label: String
    @State var date: Date
    let earliest: Date?
    let latest: Date?
    let select: (Date) -> Void
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    #if os(iOS)
    @State private var height: CGFloat = 464
    #endif

    var body: some View {
        #if os(macOS)
        content
            .padding(16)
            .frame(width: 304)
            .background(HandoffStyle.paper)
        #else
        ScrollView {
            content
                .padding(.horizontal, 16)
                .padding(.top, 22)
                .padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .olSheet(grabber: false)
        .olHaptic(.selection, trigger: date)
        #endif
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if os(iOS)
            Text(label)
                .font(.title3.bold())
                .padding(.horizontal, 8)
                .accessibilityAddTraits(.isHeader)
            #endif
            CalendarMonthPicker(selection: date, calendar: calendar, earliest: earliest, latest: latest) { date = $0 }
                .accessibilityLabel(label)
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button { dismiss() } label: {
                    Text("Cancel").font(HandoffStyle.label).handoffTarget()
                }
                .handoffPress()
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("handoff.date.cancel")
                if !type.isAccessibilitySize { Spacer(minLength: 4) }
                Button {
                    select(date)
                    dismiss()
                } label: {
                    Text("Use \(date, format: .dateTime.day().month(.abbreviated))")
                }
                .buttonStyle(HandoffPrimary())
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityIdentifier("handoff.date.confirm")
            }
            .padding(.horizontal, 6)
        }
        .foregroundStyle(HandoffStyle.ink)
        .tint(HandoffStyle.ink)
    }
}
