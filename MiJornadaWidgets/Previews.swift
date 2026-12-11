import SwiftUI
import WidgetKit
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

/// Datos de ejemplo para ver los widgets y la isla dinámica en el lienzo de Xcode (Canvas), sin iPhone.
/// Abre cualquiera de los archivos de widget y activa el lienzo (Option + Command + Intro).
enum PreviewData {
    static let upcoming: [UpcomingDay] = (0..<7).map { offset in
        let day = Calendar.current.date(byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: .now)) ?? .now
        let off = offset == 5 || offset == 6
        return UpcomingDay(date: day, kind: off ? "off" : "shift", startMinutes: 19 * 60 + 40, endMinutes: 5 * 60 + 11)
    }

    static var working: ShiftSnapshot {
        var s = ShiftSnapshot()
        s.isWorking = true
        s.start = .now.addingTimeInterval(-3 * 3600 - 25 * 60)
        s.plannedEnd = .now.addingTimeInterval(5 * 3600)
        s.restClosed = 25 * 60
        s.incidentClosed = 12 * 60
        s.weekWorked = 22 * 3600
        s.weekExpected = 40 * 3600
        s.monthWorked = 96 * 3600
        s.monthExpected = 160 * 3600
        s.monthBalance = 3 * 3600 + 20 * 60
        s.upcoming = upcoming
        return s
    }

    static var resting: ShiftSnapshot {
        var s = working
        s.onRest = true
        s.restStart = .now.addingTimeInterval(-9 * 60)
        return s
    }

    static var incident: ShiftSnapshot {
        var s = working
        s.onIncident = true
        s.incidentStart = .now.addingTimeInterval(-6 * 60)
        return s
    }

    static var driver: ShiftSnapshot {
        var s = working
        s.vehicleMode = true
        s.inBase = false
        return s
    }

    static var driverInBase: ShiftSnapshot {
        var s = driver
        s.inBase = true
        return s
    }

    static var off: ShiftSnapshot {
        var s = ShiftSnapshot()
        s.weekWorked = 22 * 3600
        s.weekExpected = 40 * 3600
        s.monthWorked = 96 * 3600
        s.monthExpected = 160 * 3600
        s.upcoming = upcoming
        return s
    }
}

#Preview("Jornada pequeño", as: .systemSmall) {
    ShiftWidget()
} timeline: {
    ShiftEntry(date: .now, snapshot: PreviewData.working)
    ShiftEntry(date: .now, snapshot: PreviewData.resting)
    ShiftEntry(date: .now, snapshot: PreviewData.off)
}

#Preview("Jornada pantalla de bloqueo", as: .accessoryRectangular) {
    ShiftWidget()
} timeline: {
    ShiftEntry(date: .now, snapshot: PreviewData.working)
    ShiftEntry(date: .now, snapshot: PreviewData.off)
}

#Preview("Resumen del turno", as: .systemMedium) {
    DayWidget()
} timeline: {
    ShiftEntry(date: .now, snapshot: PreviewData.working)
    ShiftEntry(date: .now, snapshot: PreviewData.resting)
    ShiftEntry(date: .now, snapshot: PreviewData.incident)
    ShiftEntry(date: .now, snapshot: PreviewData.driver)
    ShiftEntry(date: .now, snapshot: PreviewData.driverInBase)
    ShiftEntry(date: .now, snapshot: PreviewData.off)
}

#Preview("Semana y mes", as: .systemMedium) {
    PeriodWidget()
} timeline: {
    ShiftEntry(date: .now, snapshot: PreviewData.working)
}

#Preview("Próximos turnos", as: .systemLarge) {
    ScheduleWidget()
} timeline: {
    ShiftEntry(date: .now, snapshot: PreviewData.working)
}

#if canImport(ActivityKit) && os(iOS)
private let attributes = ShiftAttributes(startedAt: .now.addingTimeInterval(-3 * 3600))
private let workingState = ShiftAttributes.ContentState(workedAnchor: .now.addingTimeInterval(-3 * 3600), workedFrozen: 0, onRest: false, restAnchor: nil, onIncident: false)
private let driverState = ShiftAttributes.ContentState(workedAnchor: .now.addingTimeInterval(-3 * 3600), workedFrozen: 0, onRest: false, restAnchor: nil, onIncident: false, vehicleMode: true, inBase: false)
private let restingState = ShiftAttributes.ContentState(workedAnchor: nil, workedFrozen: 2 * 3600, onRest: true, restAnchor: .now.addingTimeInterval(-9 * 60), onIncident: false)

#Preview("Pantalla de bloqueo", as: .content, using: attributes) {
    ShiftLiveActivity()
} contentStates: {
    workingState
    restingState
    driverState
}

#Preview("Isla expandida", as: .dynamicIsland(.expanded), using: attributes) {
    ShiftLiveActivity()
} contentStates: {
    workingState
    restingState
    driverState
}

#Preview("Isla compacta", as: .dynamicIsland(.compact), using: attributes) {
    ShiftLiveActivity()
} contentStates: {
    workingState
    restingState
}
#endif
