import SwiftUI
import SwiftData

@main
struct MiJornadaApp: App {
    @StateObject private var pro = ProStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        NotificationCoordinator.shared.register()
        // Órdenes de widgets, isla dinámica y reloj: se aplican a la base de datos con su hora original.
        CommandQueue.handler = {
            await MainActor.run { CommandRunner.drain(AppContainer.shared.mainContext) }
        }
        #if os(iOS)
        WatchBridge.shared.start()
        #endif
        #if os(iOS)
        GeofenceManager.shared.resumeIfNeeded()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(pro)
                .onChange(of: scenePhase) {
                    if scenePhase == .active {
                        CommandRunner.drain(AppContainer.shared.mainContext)
                        PlaceEvents.reconcileStart(AppContainer.shared.mainContext)
                        ShiftSync.refresh(AppContainer.shared.mainContext)
                        #if os(iOS)
                        GeofenceManager.shared.evaluateNow()
                        TripRecorder.shared.resumeIfNeeded(AppContainer.shared.mainContext)
                        #endif
                    }
                }
                .onOpenURL { url in
                    // mijornada://toggle: lo usa el widget para fichar.
                    if url.scheme == "mijornada", url.host == "toggle" {
                        ClockService.toggle(AppContainer.shared.mainContext)
                    }
                }
        }
        .modelContainer(AppContainer.shared)
    }
}
