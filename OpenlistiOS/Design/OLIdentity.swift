//
//  OLIdentity.swift
//  OpenlistiOS
//

import SwiftUI

/// The app's own sets wear the palette's analogous collection (Health's
/// colour per domain): each of the dock's screens has one, which its tab
/// wears while on show and its dashboard cards and posters take. A list's or
/// label's colour is the person's (`ListAccent`) and never one of these.
///
/// The brick near the deadline red stays out of the main places.
extension PhoneTab {
    var identity: OLCollectionColor {
        switch self {
        case .today: OL.collection[3]
        case .inbox: OL.collection[1]
        case .upcoming: OL.collection[4]
        case .lists: OL.collection[5]
        case .calendar: OL.collection[2]
        }
    }
}
