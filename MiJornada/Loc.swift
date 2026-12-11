import Foundation

/// Texto localizado. La clave es el texto en español (idioma base).
func L(_ key: String.LocalizationValue) -> String {
    String(localized: key)
}

/// Texto localizado con argumentos. Usa `%lld` para enteros y `%@` para textos.
func LF(_ key: String.LocalizationValue, _ args: CVarArg...) -> String {
    String(format: String(localized: key), locale: AppLocale.current, arguments: args)
}

enum AppLocale {
    /// Idioma que se está mostrando en la app (no el de la región del sistema).
    static var current: Locale {
        let identifier = Bundle.main.preferredLocalizations.first ?? "es"
        return Locale(identifier: identifier)
    }

    static var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = current
        return calendar
    }
}

/// Idioma elegido dentro de la app. Se aplica al reiniciar.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case es
    case ca
    case gl
    case eu
    case en

    var id: String { rawValue }

    /// Cada idioma se muestra en su propio idioma.
    var displayName: String {
        switch self {
        case .system: return L("Automático (idioma del sistema)")
        case .es: return "Español"
        case .ca: return "Català"
        case .gl: return "Galego"
        case .eu: return "Euskara"
        case .en: return "English"
        }
    }

    /// Identificador que se guarda en `AppleLanguages`.
    var code: String? {
        switch self {
        case .system: return nil
        case .es: return "es"
        case .ca: return "ca"
        case .gl: return "gl"
        case .eu: return "eu"
        case .en: return "en"
        }
    }

    static var stored: AppLanguage {
        guard let first = (UserDefaults.standard.array(forKey: "AppleLanguages") as? [String])?.first else {
            return .system
        }
        // Solo se considera elegido si lo guardó la app (un único idioma con uno de nuestros códigos).
        return allCases.first { $0.code == first } ?? .system
    }

    static func store(_ language: AppLanguage) {
        if let code = language.code {
            UserDefaults.standard.set([code], forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        }
    }
}
