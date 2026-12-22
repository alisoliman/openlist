//
//  OpenlistiOSWidgetBundle.swift
//  OpenlistiOSWidget
//

import SwiftUI
import WidgetKit

/// The iPhone's widgets (`Widgets` artboard): the same kinds and views as
/// the Mac's, compiled from OpenlistWidget/, with the Lock Screen's sizes,
/// the Focus Live Activity and the Say tasks control.
@main
struct OpenlistiOSWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        UpNextWidget()
        QuickAddWidget()
        ActivityWidget()
        ListWidget()
        AgendaWidget()
        WorkLiveActivity()
        SayTasksControl()
    }
}
