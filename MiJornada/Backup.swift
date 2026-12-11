import SwiftUI
import SwiftData
import UserNotifications
import UniformTypeIdentifiers

/// Documento JSON para exportar la copia de seguridad.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    static var writableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupFile: Codable {
    struct EntryDTO: Codable { var id: UUID; var start: Date; var end: Date?; var note: String }
    struct MarkDTO: Codable { var id: UUID; var day: Date; var kind: String; var amount: Double? }
    struct IncidentDTO: Codable { var id: UUID; var start: Date; var end: Date?; var text: String }
    struct BaseDTO: Codable { var id: UUID; var time: Date; var leaving: Bool; var note: String; var place: String; var isZone: Bool; var askReason: Bool? }
    struct StopDTO: Codable { var id: UUID; var start: Date; var end: Date?; var kind: String; var note: String }
    struct TripDTO: Codable { var id: UUID; var start: Date; var end: Date?; var note: String; var route: Data }
    struct PayslipDTO: Codable { var id: UUID; var createdAt: Date; var draft: PayslipDraft }

    var version = 1
    var exportedAt = Date()
    var entries: [EntryDTO] = []
    var marks: [MarkDTO] = []
    var incidents: [IncidentDTO] = []
    var baseEvents: [BaseDTO] = []
    var stops: [StopDTO] = []
    var trips: [TripDTO]? = nil
    /// Bases y zonas de trabajo (para llevarlas de un dispositivo a otro).
    var places: [WorkPlace]? = nil
    var payslips: [PayslipDTO] = []
    /// Ajustes (horario, turno, lugares...) en texto.
    var settings: [String: String] = [:]
}

/// Borrado total de los datos de la app.
@MainActor
enum DataWipe {
    /// Borra todos los registros. Con `includeSettings` también restablece los ajustes (la app vuelve al estado de recién instalada).
    static func wipe(_ context: ModelContext, includeSettings: Bool) {
        #if os(iOS)
        for trip in ClockService.openTrips(context) { _ = TripRecorder.shared.end(tripID: trip.id) }
        #endif
        func clear<T: PersistentModel>(_ type: T.Type) {
            for item in (try? context.fetch(FetchDescriptor<T>())) ?? [] { context.delete(item) }
        }
        clear(TimeEntry.self)
        clear(DayMark.self)
        clear(Incident.self)
        clear(BaseEvent.self)
        clear(Stop.self)
        clear(Trip.self)
        clear(Payslip.self)
        try? context.save()

        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        Reminders.cancelSmartExit()

        if includeSettings {
            #if os(iOS)
            GeofenceManager.shared.stopMonitoring()
            #endif
            if let domain = Bundle.main.bundleIdentifier {
                UserDefaults.standard.removePersistentDomain(forName: domain)
            }
            if let shared = UserDefaults(suiteName: AppGroup.id) {
                shared.removePersistentDomain(forName: AppGroup.id)
            }
        }
        ShiftSync.refresh(context)
    }
}

/// Exporta e importa todos los datos. Al importar solo se añade lo que falta (por identificador).
@MainActor
enum Backup {
    private static let intKeys = [
        Prefs.workingMask, Prefs.shiftStart, Prefs.shiftEnd, Prefs.paidFrom, Prefs.paidTo,
        Prefs.breakMinutes, Prefs.nightStart, Prefs.nightEnd, Prefs.reminderInMinutes, Prefs.reminderOutMinutes
    ]
    private static let doubleKeys = [Prefs.dailyHours]
    private static let boolKeys = [
        Prefs.breakCounts, Prefs.smartExit, Prefs.contractTemporary, Prefs.onboardingDone,
        Prefs.reminderInOn, Prefs.reminderOutOn, Prefs.autoStartAtBase
    ]
    private static let stringKeys = [Prefs.workPlace, Prefs.reportName, Prefs.reportCompany]

    static func export(_ context: ModelContext) throws -> Data {
        var file = BackupFile()
        file.entries = try context.fetch(FetchDescriptor<TimeEntry>()).map {
            .init(id: $0.id, start: $0.start, end: $0.end, note: $0.note)
        }
        file.marks = try context.fetch(FetchDescriptor<DayMark>()).map {
            .init(id: $0.id, day: $0.day, kind: $0.kindRaw, amount: $0.amount)
        }
        file.incidents = try context.fetch(FetchDescriptor<Incident>()).map {
            .init(id: $0.id, start: $0.start, end: $0.end, text: $0.text)
        }
        file.baseEvents = try context.fetch(FetchDescriptor<BaseEvent>()).map {
            .init(id: $0.id, time: $0.time, leaving: $0.leaving, note: $0.note, place: $0.place, isZone: $0.isZone, askReason: $0.askReason)
        }
        file.stops = try context.fetch(FetchDescriptor<Stop>()).map {
            .init(id: $0.id, start: $0.start, end: $0.end, kind: $0.kind, note: $0.note)
        }
        file.places = WorkPlaces.load()
        file.trips = try context.fetch(FetchDescriptor<Trip>()).map {
            .init(id: $0.id, start: $0.start, end: $0.end, note: $0.note, route: $0.routeData)
        }
        file.payslips = try context.fetch(FetchDescriptor<Payslip>()).map {
            .init(id: $0.id, createdAt: $0.createdAt, draft: $0.draft)
        }

        let defaults = UserDefaults.standard
        for key in intKeys + doubleKeys + boolKeys + stringKeys {
            if let value = defaults.object(forKey: key) { file.settings[key] = "\(value)" }
        }
        if let places = defaults.data(forKey: WorkPlaces.key) {
            file.settings[WorkPlaces.key] = places.base64EncodedString()
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(file)
    }

    /// Devuelve cuántos registros se han añadido.
    @discardableResult
    static func importData(_ data: Data, into context: ModelContext) throws -> Int {
        let file = try JSONDecoder().decode(BackupFile.self, from: data)
        var added = 0

        let entryIDs = Set(try context.fetch(FetchDescriptor<TimeEntry>()).map(\.id))
        for dto in file.entries where !entryIDs.contains(dto.id) {
            let item = TimeEntry(start: dto.start, end: dto.end, note: dto.note)
            item.id = dto.id
            context.insert(item)
            added += 1
        }
        let markIDs = Set(try context.fetch(FetchDescriptor<DayMark>()).map(\.id))
        for dto in file.marks where !markIDs.contains(dto.id) {
            let item = DayMark(day: dto.day, kind: DayKind(rawValue: dto.kind) ?? .vacation, amount: dto.amount ?? 0)
            item.id = dto.id
            context.insert(item)
            added += 1
        }
        let incidentIDs = Set(try context.fetch(FetchDescriptor<Incident>()).map(\.id))
        for dto in file.incidents where !incidentIDs.contains(dto.id) {
            let item = Incident(start: dto.start, end: dto.end, text: dto.text)
            item.id = dto.id
            context.insert(item)
            added += 1
        }
        let baseIDs = Set(try context.fetch(FetchDescriptor<BaseEvent>()).map(\.id))
        for dto in file.baseEvents where !baseIDs.contains(dto.id) {
            let item = BaseEvent(time: dto.time, leaving: dto.leaving, note: dto.note, place: dto.place, isZone: dto.isZone)
            item.askReason = dto.askReason ?? false
            item.id = dto.id
            context.insert(item)
            added += 1
        }
        let stopIDs = Set(try context.fetch(FetchDescriptor<Stop>()).map(\.id))
        for dto in file.stops where !stopIDs.contains(dto.id) {
            let item = Stop(start: dto.start, end: dto.end, kind: dto.kind, note: dto.note)
            item.id = dto.id
            context.insert(item)
            added += 1
        }
        var places = WorkPlaces.load()
        for place in file.places ?? [] where !places.contains(where: { $0.id == place.id }) {
            places.append(place)
            added += 1
        }
        if let imported = file.places, !imported.isEmpty {
            WorkPlaces.save(places)
            #if os(iOS)
            GeofenceManager.shared.resumeIfNeeded()
            #endif
        }
        let tripIDs = Set(try context.fetch(FetchDescriptor<Trip>()).map(\.id))
        for dto in file.trips ?? [] where !tripIDs.contains(dto.id) {
            let item = Trip(start: dto.start, end: dto.end, note: dto.note)
            item.routeData = dto.route
            item.id = dto.id
            context.insert(item)
            added += 1
        }
        let slipIDs = Set(try context.fetch(FetchDescriptor<Payslip>()).map(\.id))
        for dto in file.payslips where !slipIDs.contains(dto.id) {
            let item = Payslip(draft: dto.draft)
            item.id = dto.id
            item.createdAt = dto.createdAt
            context.insert(item)
            added += 1
        }
        try context.save()

        // Los ajustes solo se aplican si en este dispositivo aún no se ha configurado nada.
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Prefs.shiftStart) == nil, defaults.object(forKey: Prefs.onboardingDone) == nil {
            for (key, text) in file.settings {
                if intKeys.contains(key), let value = Int(text) { defaults.set(value, forKey: key) }
                else if doubleKeys.contains(key), let value = Double(text) { defaults.set(value, forKey: key) }
                else if boolKeys.contains(key) { defaults.set(text == "1" || text == "true", forKey: key) }
                else if stringKeys.contains(key) { defaults.set(text, forKey: key) }
                else if key == WorkPlaces.key, let raw = Data(base64Encoded: text) { defaults.set(raw, forKey: key) }
            }
        }
        ShiftSync.refresh(context)
        return added
    }
}
