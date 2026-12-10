//
//  OpenlistWidgetBundle.swift
//  OpenlistWidget
//

import SwiftUI
import WidgetKit

/// The Mac's widgets: the 2030 `Widgets` artboard's, and no others.
@main
struct OpenlistWidgetBundle: WidgetBundle {
    /// In the order the widget gallery lists them.
    var body: some Widget {
        TodayWidget()
        UpNextWidget()
        QuickAddWidget()
        ActivityWidget()
        ListWidget()
        AgendaWidget()
        SayTasksControl()
    }
}
