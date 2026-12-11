import Foundation

/// Una orden dada desde un widget, la isla dinámica o el reloj. Lleva la hora exacta en que se pulsó
/// para que, aunque la app la procese más tarde, el registro quede a la hora real.
struct ShiftCommand: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case toggle        // fichar entrada o salida
        case finish        // fin de jornada
        case incident      // abrir una incidencia
        case incidentEnd   // cerrar la incidencia abierta
        case rest          // empezar o terminar un descanso
        case baseEnter     // entro en base (modo conductor)
        case baseLeave     // salgo de base (modo conductor)
    }

    var id = UUID()
    var kind: Kind
    var time = Date()
}

/// Cola compartida (App Group). La app la vacía y la aplica a la base de datos.
enum CommandQueue {
    private static let key = "shiftCommands"
    private static var defaults: UserDefaults { UserDefaults(suiteName: AppGroup.id) ?? .standard }

    /// La app lo define al arrancar: aplica las órdenes pendientes. En un widget está vacío.
    static var handler: (() async -> Void)?

    static func enqueue(_ command: ShiftCommand) {
        var list = pending()
        guard !list.contains(where: { $0.id == command.id }) else { return }
        list.append(command)
        write(list)
    }

    static func pending() -> [ShiftCommand] {
        guard let data = defaults.data(forKey: key), let list = try? JSONDecoder().decode([ShiftCommand].self, from: data) else {
            return []
        }
        return list.sorted { $0.time < $1.time }
    }

    static func remove(_ ids: Set<UUID>) {
        write(pending().filter { !ids.contains($0.id) })
    }

    private static func write(_ list: [ShiftCommand]) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: key)
        }
    }
}
