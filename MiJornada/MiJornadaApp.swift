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
        WindowGroup(id: "main") {
            RootView()
                .environmentObject(pro)
                .onChange(of: scenePhase) {
                    if scenePhase == .active {
                        CommandRunner.drain(AppContainer.shared.mainContext)
                        PlaceEvents.reconcileStart(AppContainer.shared.mainContext)
                        ShiftSync.refresh(AppContainer.shared.mainContext)
                        AutoBackup.runIfNeeded(AppContainer.shared.mainContext)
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
        #if os(macOS)
        .defaultSize(width: 1180, height: 780)
        .commands { JornadaCommands() }
        #endif

        #if os(macOS)
        MenuBarExtra {
            MenuBarContent()
        } label: {
            MenuBarLabel()
        }
        .menuBarExtraStyle(.menu)
        .modelContainer(AppContainer.shared)

        Settings {
            SettingsView()
                .environmentObject(pro)
                .modelContainer(AppContainer.shared)
                .frame(width: 600, height: 700)
        }
        #endif
    }
}
