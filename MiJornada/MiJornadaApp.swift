import SwiftUI
import SwiftData

@main
struct MiJornadaApp: App {
    @StateObject private var pro = ProStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        NotificationCoordinator.shared.register()
        #if os(iOS)
        GeofenceManager.shared.resumeIfNeeded()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(pro)
                .onChange(of: scenePhase) {
                    if scenePhase == .active { ShiftSync.refresh(AppContainer.shared.mainContext) }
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
