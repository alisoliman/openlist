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
/// Collection 0 (brick, beside danger's red) and 4 (straw) aren't a screen's:
/// 0 suits no set where red could read as late; 4 is free for a fifth.
extension PhoneTab {
    var identity: OLCollectionColor {
        switch self {
        case .today: OL.collection[3]
        case .lists: OL.collection[5]
        case .calendar: OL.collection[2]
        }
    }
}
