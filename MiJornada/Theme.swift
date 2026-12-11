import SwiftUI

/// Colores y piezas comunes del diseño: fondo de página, tarjetas y títulos de sección.
enum MJ {
    static var page: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(uiColor: .systemGroupedBackground)
        #endif
    }

    static var card: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(uiColor: .secondarySystemGroupedBackground)
        #endif
    }

    static let working = LinearGradient(colors: [Color(red: 0.95, green: 0.27, blue: 0.30), Color(red: 1.0, green: 0.52, blue: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let ready = LinearGradient(colors: [Color(red: 0.12, green: 0.76, blue: 0.45), Color(red: 0.08, green: 0.62, blue: 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let locked = LinearGradient(colors: [Color.gray.opacity(0.7), Color.gray.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension View {
    /// Fondo de tarjeta: esquinas suaves, borde fino y una sombra apenas visible.
    func mjCardBackground(tint: Color? = nil) -> some View {
        background(
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(MJ.card)
                if let tint {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(tint.opacity(0.12))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.05), radius: 8, y: 2)
        )
    }

    /// Fondo de página para pantallas con tarjetas.
    func mjPageBackground() -> some View {
        background(MJ.page.ignoresSafeArea())
    }
}

/// Título de una tarjeta, con su icono.
struct MJTitle: View {
    let title: LocalizedStringKey
    let systemImage: String

    init(_ title: LocalizedStringKey, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            Text(title).font(.headline)
        } icon: {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
        }
    }
}

/// El botón grande de Hoy: se hunde un poco al pulsarlo.
struct HeroPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
