import SwiftUI
import UniformTypeIdentifiers

// MARK: - Documento para .fileExporter

struct ExportFile: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .pdf] }
    static var writableContentTypes: [UTType] { [.commaSeparatedText, .pdf] }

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

// MARK: - Datos del informe

struct ReportRow: Identifiable {
    let id = UUID()
    let day: String
    let intervals: String
    let worked: String
    let expected: String
    let balance: String
}

struct ReportTotal: Identifiable {
    let id = UUID()
    let label: String
    let value: String
}

// MARK: - Exportación

enum ExportService {
    /// CSV con separador ";" (Excel en español) y BOM para que respete los acentos.
    static func csv(entries: [TimeEntry], incidents: [Incident] = []) -> Data {
        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"

        var lines = [[L("Fecha"), L("Entrada"), L("Salida"), L("Minutos"), L("Nota")].joined(separator: ";")]
        for entry in entries.sorted(by: { $0.start < $1.start }) {
            let endText = entry.end.map { timeFormatter.string(from: $0) } ?? ""
            let minutes = Int((entry.duration() / 60).rounded())
            let columns = [
                dayFormatter.string(from: entry.start),
                timeFormatter.string(from: entry.start),
                endText,
                String(minutes),
                escape(entry.note)
            ]
            lines.append(columns.joined(separator: ";"))
        }
        if !incidents.isEmpty {
            lines.append("")
            lines.append([L("Incidencia"), L("Fecha"), L("Inicio"), L("Fin"), L("Texto")].joined(separator: ";"))
            for incident in incidents.sorted(by: { $0.start < $1.start }) {
                let columns = [
                    L("Incidencia"),
                    dayFormatter.string(from: incident.start),
                    timeFormatter.string(from: incident.start),
                    incident.end.map { timeFormatter.string(from: $0) } ?? "",
                    escape(incident.text)
                ]
                lines.append(columns.joined(separator: ";"))
            }
        }
        let text = "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
        return Data(text.utf8)
    }

    private static func escape(_ value: String) -> String {
        var text = value
        // Evita que una celda se interprete como fórmula en Excel/Numbers.
        if let first = text.first, "=+-@".contains(first) {
            text = "'" + text
        }
        if text.contains(";") || text.contains("\"") || text.contains("\n") || text.contains("\r") {
            text = "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return text
    }

    /// PDF de una página A4 con el resumen del mes.
    @MainActor
    static func pdf(title: String, worker: String, company: String, rows: [ReportRow], totals: [ReportTotal], incidents: [String]) -> Data? {
        let renderer = ImageRenderer(content: ReportPDFView(title: title, worker: worker, company: company, rows: rows, totals: totals, incidents: incidents))
        let data = NSMutableData()
        var finished = false
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: data as CFMutableData),
                  let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            context.closePDF()
            finished = true
        }
        return finished ? (data as Data) : nil
    }
}

// MARK: - Vista del PDF

struct ReportPDFView: View {
    let title: String
    let worker: String
    let company: String
    let rows: [ReportRow]
    let totals: [ReportTotal]
    let incidents: [String]

    /// Líneas que caben en la hoja; el resto se resume.
    private static let maxRows = 31
    private static let maxIncidents = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mi Jornada · Registro personal")
                .font(.system(size: 10))
                .foregroundStyle(.gray)
            Text(title)
                .font(.system(size: 20, weight: .bold))

            if !worker.isEmpty || !company.isEmpty {
                HStack(alignment: .top, spacing: 24) {
                    if !worker.isEmpty {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Persona trabajadora").font(.system(size: 8)).foregroundStyle(.gray)
                            Text(worker).font(.system(size: 11, weight: .semibold))
                        }
                    }
                    if !company.isEmpty {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Empresa").font(.system(size: 8)).foregroundStyle(.gray)
                            Text(company).font(.system(size: 11, weight: .semibold))
                        }
                    }
                }
            }
            Divider()

            HStack(spacing: 6) {
                Text("Día").frame(width: 62, alignment: .leading)
                Text("Fichajes").frame(maxWidth: .infinity, alignment: .leading)
                Text("Trabajado").frame(width: 70, alignment: .trailing)
                Text("Esperado").frame(width: 70, alignment: .trailing)
                Text("Saldo").frame(width: 74, alignment: .trailing)
            }
            .font(.system(size: 9, weight: .bold))

            ForEach(rows.prefix(Self.maxRows)) { row in
                HStack(spacing: 6) {
                    Text(row.day).frame(width: 62, alignment: .leading)
                    Text(row.intervals).frame(maxWidth: .infinity, alignment: .leading)
                    Text(row.worked).frame(width: 70, alignment: .trailing)
                    Text(row.expected).frame(width: 70, alignment: .trailing)
                    Text(row.balance).frame(width: 74, alignment: .trailing)
                }
                .font(.system(size: 9))
                .lineLimit(1)
            }

            Divider()

            ForEach(totals) { total in
                HStack {
                    Text(total.label).font(.system(size: 10, weight: .semibold))
                    Spacer()
                    Text(total.value).font(.system(size: 10))
                }
            }

            if !incidents.isEmpty {
                Divider()
                Text("Incidencias").font(.system(size: 10, weight: .bold))
                ForEach(Array(incidents.prefix(Self.maxIncidents).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.system(size: 8)).lineLimit(2)
                }
                if incidents.count > Self.maxIncidents {
                    Text("+\(incidents.count - Self.maxIncidents)").font(.system(size: 8)).foregroundStyle(.gray)
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 40) {
                signatureBox("Firma de la persona trabajadora")
                signatureBox("Firma de la empresa")
            }

            Text("Registro elaborado por el propio usuario con Mi Jornada. Documento informativo; las cifras son estimaciones orientativas.")
                .font(.system(size: 8))
                .foregroundStyle(.gray)
        }
        .padding(36)
        .frame(width: 595, height: 842, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(Color.black)
        .environment(\.colorScheme, .light)
    }

    private func signatureBox(_ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Rectangle().fill(Color.gray).frame(height: 0.5).padding(.top, 34)
            Text(label).font(.system(size: 8)).foregroundStyle(.gray)
        }
        .frame(maxWidth: .infinity)
    }
}
