import Foundation
import SwiftData
import WidgetKit
#if os(iOS)
import ActivityKit
#endif

/// Mantiene al día el widget y la actividad en vivo con el estado del turno.
@MainActor
enum ShiftSync {
    static func refresh(_ context: ModelContext) {
        var snapshot = ShiftSnapshot()
        if let open = ClockService.openEntries(context).min(by: { $0.start < $1.start }) {
            let start = open.start
            let stops = (try? context.fetch(FetchDescriptor<Stop>(predicate: #Predicate { $0.start >= start }))) ?? []
            let incidents = (try? context.fetch(FetchDescriptor<Incident>(predicate: #Predicate { $0.start >= start || $0.end == nil }))) ?? []
            let clocks = ShiftClocks.compute(entries: [open], stops: stops, incidents: incidents, now: Date())
            snapshot = ShiftSnapshot(
                isWorking: true,
                start: start,
                restSeconds: clocks.rest,
                onIncident: incidents.contains { $0.end == nil }
            )
        }
        ShiftSnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        #if os(iOS)
        syncLiveActivity(snapshot)
        #endif
    }

    #if os(iOS)
    private static func syncLiveActivity(_ snapshot: ShiftSnapshot) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let activities = Activity<ShiftAttributes>.activities
        guard snapshot.isWorking, let start = snapshot.start, let anchor = snapshot.workedAnchor else {
            for activity in activities {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
            return
        }
        let content = ActivityContent(
            state: ShiftAttributes.ContentState(workedAnchor: anchor, onIncident: snapshot.onIncident),
            staleDate: nil
        )
        if let current = activities.first {
            Task { await current.update(content) }
        } else {
            // Solo se puede iniciar con la app en primer plano; si se ficha en segundo plano,
            // arranca la próxima vez que abras la app.
            _ = try? Activity.request(attributes: ShiftAttributes(startedAt: start), content: content, pushType: nil)
        }
    }
    #endif
}
