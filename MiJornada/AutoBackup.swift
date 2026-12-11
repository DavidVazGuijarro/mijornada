import Foundation
import SwiftData

/// Copia de seguridad automática: una al día, en la carpeta de documentos de la app (visible en Archivos).
/// Guarda las últimas 14 y borra las más viejas. Es la misma copia que la exportación manual.
@MainActor
enum AutoBackup {
    private static let keepCount = 14
    private static let minInterval: TimeInterval = 20 * 3600

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Prefs.autoBackup) as? Bool ?? true
    }

    static var folder: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("Copias", isDirectory: true)
    }

    static var lastRun: Date? {
        let value = UserDefaults.standard.double(forKey: Prefs.autoBackupLast)
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }

    /// Hace la copia si toca (no más de una al día). Devuelve `true` si la hizo.
    @discardableResult
    static func runIfNeeded(_ context: ModelContext, force: Bool = false) -> Bool {
        guard isEnabled || force, let folder else { return false }
        if !force, let last = lastRun, Date().timeIntervalSince(last) < minInterval { return false }
        do {
            let data = try Backup.export(context)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stamp = DateFormatter()
            stamp.dateFormat = "yyyy-MM-dd-HHmm"
            stamp.locale = Locale(identifier: "en_US_POSIX")
            let url = folder.appendingPathComponent("MiJornada-\(stamp.string(from: Date())).json")
            try data.write(to: url, options: .atomic)
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Prefs.autoBackupLast)
            prune(folder)
            return true
        } catch {
            return false
        }
    }

    private static func prune(_ folder: URL) {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("MiJornada-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in files.dropFirst(keepCount) {
            try? FileManager.default.removeItem(at: old)
        }
    }
}
