import SwiftUI
import SwiftData

@main
struct MiJornadaApp: App {
    @StateObject private var pro = ProStore()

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
        }
        .modelContainer(AppContainer.shared)
    }
}
