import WidgetKit
import SwiftUI

@main
struct MiJornadaWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ShiftWidget()
        DayWidget()
        PeriodWidget()
        ScheduleWidget()
        ShiftLiveActivity()
    }
}
