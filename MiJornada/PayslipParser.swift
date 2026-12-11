import Foundation

/// Datos de una nómina tal como se leen (o se corrigen a mano). Un 0 significa "no detectado".
struct PayslipDraft: Equatable, Codable {
    var year = 0
    var month = 0
    var gross = 0.0
    var net = 0.0
    var totalDeductions = 0.0
    var irpfPercent = 0.0
    var irpf = 0.0
    var baseCC = 0.0
    var ssCC = 0.0
    var ssUnemployment = 0.0
    var ssTraining = 0.0
    var ssMEI = 0.0
    var pctCC = 0.0
    var pctUnemployment = 0.0
    var pctTraining = 0.0
    var pctMEI = 0.0
    var nightQty = 0.0
    var nightAmount = 0.0
    var overtimeQty = 0.0
    var overtimeAmount = 0.0

    /// Se han leído al menos las cifras principales.
    var hasCoreFigures: Bool { gross > 0 || net > 0 }
}

/// Lee los campos de una nómina a partir de su texto (PDF o reconocimiento de imagen).
/// Es una lectura aproximada: la persona siempre revisa y corrige los datos antes de guardar.
enum PayslipParser {
    private struct Token {
        let value: Double
        let isPercent: Bool
    }

    static func parse(_ text: String) -> PayslipDraft {
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let normalized = lines.map(normalize)

        var draft = PayslipDraft()
        (draft.year, draft.month) = period(in: normalized)

        draft.gross = lastAmount(after: ["total devengado", "total devengos", "total percepciones", "total remuneraciones"], lines: normalized)
        draft.totalDeductions = lastAmount(after: ["total a deducir", "total deducciones", "total deduc"], lines: normalized)
        draft.net = lastAmount(after: ["liquido a percibir", "liquido total", "total liquido", "neto a percibir", "liquido"], lines: normalized)

        if let cc = concept(["contingencias comunes", "cont. comunes", "contingencias generales", "cont. generales", "cont.comunes"], lines: normalized) {
            draft.pctCC = cc.percent
            draft.baseCC = cc.base
            draft.ssCC = cc.amount
        }
        if let item = concept(["desempleo"], lines: normalized) {
            draft.pctUnemployment = item.percent
            draft.ssUnemployment = item.amount
            if draft.baseCC == 0 { draft.baseCC = item.base }
        }
        if let item = concept(["formacion profesional", "formacion prof", "f. profesional"], lines: normalized) {
            draft.pctTraining = item.percent
            draft.ssTraining = item.amount
        }
        if let item = concept(["equidad intergeneracional", "mecanismo de equidad"], lines: normalized)
            ?? conceptWord("mei", lines: normalized) {
            draft.pctMEI = item.percent
            draft.ssMEI = item.amount
        }
        if let item = concept(["irpf", "i.r.p.f", "retencion a cuenta", "retencion"], lines: normalized, requiresPercent: true) {
            draft.irpfPercent = item.percent
            draft.irpf = item.amount
        }

        if let item = quantityConcept(["nocturn"], lines: normalized) {
            draft.nightQty = item.qty
            draft.nightAmount = item.amount
        }
        if let item = quantityConcept(["horas extra", "hora extra", "h. extra", "h.extra", "horas extraordinarias", "horas ext"], lines: normalized) {
            draft.overtimeQty = item.qty
            draft.overtimeAmount = item.amount
        }
        return draft
    }

    // MARK: - Búsqueda de conceptos

    private struct Concept {
        var percent = 0.0
        var base = 0.0
        var amount = 0.0
    }

    private static func concept(_ keywords: [String], lines: [String], requiresPercent: Bool = false) -> Concept? {
        for (index, line) in lines.enumerated() where keywords.contains(where: { line.contains($0) }) {
            if let found = conceptValues(from: lines, at: index), !requiresPercent || found.percent > 0 {
                return found
            }
        }
        return nil
    }

    private static func conceptWord(_ word: String, lines: [String]) -> Concept? {
        guard let regex = try? NSRegularExpression(pattern: "\\b\(word)\\b") else { return nil }
        for (index, line) in lines.enumerated() {
            let range = NSRange(line.startIndex..., in: line)
            if regex.firstMatch(in: line, range: range) != nil, let found = conceptValues(from: lines, at: index) {
                return found
            }
        }
        return nil
    }

    /// Interpreta los números de la línea (o de las dos siguientes si la línea no trae ninguno).
    private static func conceptValues(from lines: [String], at index: Int) -> Concept? {
        var tokens = numbers(in: lines[index])
        var offset = 1
        while tokens.isEmpty, offset <= 2, index + offset < lines.count {
            tokens = numbers(in: lines[index + offset])
            offset += 1
        }
        guard !tokens.isEmpty else { return nil }

        var percent = tokens.first(where: { $0.isPercent })?.value
        var rest = tokens.filter { !$0.isPercent }
        if percent == nil, rest.count >= 2, rest[0].value <= 40, rest[1].value > rest[0].value {
            percent = rest.removeFirst().value
        }
        guard let amount = rest.last?.value else {
            return percent.map { Concept(percent: $0, base: 0, amount: 0) }
        }
        return Concept(percent: percent ?? 0, base: rest.count >= 2 ? rest[0].value : 0, amount: amount)
    }

    private static func quantityConcept(_ keywords: [String], lines: [String]) -> (qty: Double, amount: Double)? {
        for (index, line) in lines.enumerated() where keywords.contains(where: { line.contains($0) }) {
            // Evita las líneas que son el texto de ayuda de un concepto sin importes.
            var tokens = numbers(in: line).filter { !$0.isPercent }
            if tokens.isEmpty, index + 1 < lines.count {
                tokens = numbers(in: lines[index + 1]).filter { !$0.isPercent }
            }
            guard let amount = tokens.last?.value else { continue }
            return (tokens.count >= 2 ? tokens[0].value : 0, amount)
        }
        return nil
    }

    /// Último importe de la línea que contiene alguna de las etiquetas (o de las siguientes).
    private static func lastAmount(after labels: [String], lines: [String]) -> Double {
        for label in labels {
            for (index, line) in lines.enumerated() where line.contains(label) {
                for offset in 0...2 where index + offset < lines.count {
                    let tokens = numbers(in: lines[index + offset]).filter { !$0.isPercent }
                    if let value = tokens.last?.value, value > 0 { return value }
                }
            }
        }
        return 0
    }

    // MARK: - Números y fechas

    /// Quita mayúsculas y tildes para comparar etiquetas.
    static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            .lowercased()
    }

    /// Importes con coma decimal ("1.234,56", "4,70 %"). Se ignoran las fechas y los enteros sueltos.
    private static func numbers(in line: String) -> [Token] {
        guard let regex = try? NSRegularExpression(pattern: "(\\d{1,3}(?:\\.\\d{3})+|\\d+),(\\d{1,4})\\s*(%)?") else { return [] }
        let range = NSRange(line.startIndex..., in: line)
        return regex.matches(in: line, range: range).compactMap { match in
            guard let whole = Range(match.range(at: 1), in: line),
                  let decimals = Range(match.range(at: 2), in: line),
                  let value = Double(line[whole].replacingOccurrences(of: ".", with: "") + "." + line[decimals]) else { return nil }
            return Token(value: value, isPercent: match.range(at: 3).location != NSNotFound)
        }
    }

    private static let monthNames: [String: Int] = [
        "enero": 1, "febrero": 2, "marzo": 3, "abril": 4, "mayo": 5, "junio": 6,
        "julio": 7, "agosto": 8, "septiembre": 9, "setiembre": 9, "octubre": 10, "noviembre": 11, "diciembre": 12,
        "gener": 1, "febrer": 2, "marc": 3, "maig": 5, "juny": 6, "juliol": 7, "agost": 8,
        "setembre": 9, "novembre": 11, "desembre": 12,
        "xaneiro": 1, "febreiro": 2, "maio": 5, "xuno": 6, "xullo": 7, "setembro": 9, "outubro": 10, "decembro": 12
    ]

    private static func period(in lines: [String]) -> (Int, Int) {
        let joined = lines.joined(separator: "\n")
        let names = monthNames.keys.sorted { $0.count > $1.count }.joined(separator: "|")
        if let regex = try? NSRegularExpression(pattern: "\\b(\(names))\\b[^0-9\\n]{0,12}(20\\d{2})"),
           let match = regex.firstMatch(in: joined, range: NSRange(joined.startIndex..., in: joined)),
           let nameRange = Range(match.range(at: 1), in: joined),
           let yearRange = Range(match.range(at: 2), in: joined),
           let month = monthNames[String(joined[nameRange])],
           let year = Int(joined[yearRange]) {
            return (year, month)
        }
        if let regex = try? NSRegularExpression(pattern: "(\\d{1,2})[/.\\-](\\d{1,2})[/.\\-](20\\d{2})"),
           let match = regex.firstMatch(in: joined, range: NSRange(joined.startIndex..., in: joined)),
           let monthRange = Range(match.range(at: 2), in: joined),
           let yearRange = Range(match.range(at: 3), in: joined),
           let month = Int(joined[monthRange]), (1...12).contains(month),
           let year = Int(joined[yearRange]) {
            return (year, month)
        }
        return (0, 0)
    }
}
