//
//  CalendarScreen.swift
//  OpenlistiOS
//

import SwiftUI

/// Calendar's seven days (`PhoneCalendar`): placeholder until its page lands.
struct CalendarScreen: View {
    var body: some View {
        OLScreen(identifier: PhoneRoute.calendar.screenIdentifier) {
            OLTitle("Calendar")
        }
    }
}
