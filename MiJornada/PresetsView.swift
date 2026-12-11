import SwiftUI

/// Edición de las listas de motivos: incidencias rápidas y salidas tardías de base.
struct PresetsView: View {
    var body: some View {
        Form {
            PresetList(
                title: "Incidencias rápidas",
                footer: "Botones que abren una incidencia con un toque en la pantalla Hoy. Siempre puedes escribir otro motivo.",
                kind: .incident
            )
            PresetList(
                title: "Motivos de salida tardía",
                footer: "Se ofrecen cuando sales de base más tarde de lo previsto. En la notificación salen los tres primeros.",
                kind: .departure
            )
            PresetList(
                title: "Motivos para empezar antes",
                footer: "Se ofrecen cuando pulsas Iniciar jornada antes de tu hora de inicio o en un día que no trabajas.",
                kind: .earlyStart
            )
        }
        .formStyle(.grouped)
        .navigationTitle("Motivos")
    }
}

private struct PresetItem: Identifiable {
    let id = UUID()
    var text: String
}

private struct PresetList: View {
    let title: LocalizedStringKey
    let footer: LocalizedStringKey
    let kind: Presets.Kind
    @State private var items: [PresetItem]

    init(title: LocalizedStringKey, footer: LocalizedStringKey, kind: Presets.Kind) {
        self.title = title
        self.footer = footer
        self.kind = kind
        _items = State(initialValue: Presets.list(kind).map { PresetItem(text: $0) })
    }

    var body: some View {
        Section {
            ForEach($items) { $item in
                TextField("Motivo", text: $item.text)
            }
            .onDelete { offsets in
                items.remove(atOffsets: offsets)
                store()
            }
            Button {
                items.append(PresetItem(text: ""))
            } label: {
                Label("Añadir un motivo", systemImage: "plus")
            }
            Button("Restaurar los de fábrica", role: .destructive) {
                Presets.reset(kind)
                items = Presets.list(kind).map { PresetItem(text: $0) }
                NotificationCoordinator.shared.register()
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
        .onChange(of: items.map(\.text)) {
            store()
        }
    }

    private func store() {
        let cleaned = items
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        Presets.save(cleaned, kind)
        NotificationCoordinator.shared.register()
    }
}
