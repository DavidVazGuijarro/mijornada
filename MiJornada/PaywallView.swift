import SwiftUI

struct PaywallView: View {
    @EnvironmentObject private var pro: ProStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Image(systemName: "checkmark.seal")
                    .font(.system(size: 56))
                    .foregroundStyle(Color.accentColor)

                Text("Mi Jornada Pro")
                    .font(.largeTitle.bold())

                VStack(alignment: .leading, spacing: 14) {
                    feature("clock.arrow.circlepath", "Historial completo", "Consulta todos los meses, no solo los últimos 30 días.")
                    feature("arrow.down.doc", "Exportar PDF y CSV", "Un informe mensual para guardar o enviar.")
                    feature("eurosign.circle", "Indemnización en el finiquito", "Calcula la indemnización por despido o fin de contrato.")
                    feature("doc.text.magnifyingglass", "Análisis de nóminas", "Lee tu nómina, comprueba las cuentas y la compara con tus horas.")
                    feature("location", "Fichaje automático", "Ficha la entrada al llegar al trabajo y te pregunta al salir.")
                    feature("icloud", "Sincronización con iCloud", "Tus fichajes en iPhone, iPad y Mac.")
                }
                .frame(maxWidth: 420, alignment: .leading)

                VStack(spacing: 10) {
                    Button {
                        Task { await pro.buy() }
                    } label: {
                        Text(buyTitle)
                            .font(.headline)
                            .frame(maxWidth: 320)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(pro.isWorking)

                    Text("Pago único. Sin suscripciones ni anuncios.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Button("Restaurar compras") {
                        Task { await pro.restore() }
                    }
                    .buttonStyle(.borderless)
                    .disabled(pro.isWorking)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .onChange(of: pro.isPro) {
                if pro.isPro { dismiss() }
            }
            .alert("Aviso", isPresented: Binding(
                get: { pro.errorMessage != nil },
                set: { if !$0 { pro.errorMessage = nil } }
            )) {
                Button("Aceptar", role: .cancel) {}
            } message: {
                Text(pro.errorMessage ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    private var buyTitle: String {
        if let price = pro.product?.displayPrice {
            return LF("Desbloquear Pro · %@", price)
        }
        return L("Desbloquear Pro")
    }

    private func feature(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .frame(width: 28)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
