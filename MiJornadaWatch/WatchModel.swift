import SwiftUI
import WatchConnectivity

/// Estado del turno en el reloj. Recibe el estado del iPhone y le manda las órdenes con su hora exacta.
final class WatchModel: NSObject, ObservableObject, WCSessionDelegate {
    @Published var snapshot = ShiftSnapshot()
    @Published var phoneReachable = false

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Manda una orden al iPhone y actualiza la pantalla al momento.
    func send(_ kind: ShiftCommand.Kind) {
        let command = ShiftCommand(kind: kind)
        snapshot.apply(command)
        guard let data = try? JSONEncoder().encode(command) else { return }
        let payload: [String: Any] = ["command": data]
        // Entrega garantizada aunque el iPhone no esté a mano en este momento.
        WCSession.default.transferUserInfo(payload)
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    private func load(_ context: [String: Any]) {
        guard let data = context["snapshot"] as? Data, let value = try? JSONDecoder().decode(ShiftSnapshot.self, from: data) else { return }
        DispatchQueue.main.async { self.snapshot = value }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        load(session.receivedApplicationContext)
        DispatchQueue.main.async { self.phoneReachable = session.isReachable }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        load(applicationContext)
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async { self.phoneReachable = session.isReachable }
    }
}
