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

    static let accent = Color(red: 0.30, green: 0.38, blue: 0.95)
    static let brand = LinearGradient(colors: [Color(red: 0.30, green: 0.38, blue: 0.95), Color(red: 0.55, green: 0.32, blue: 0.90)], startPoint: .topLeading, endPoint: .bottomTrailing)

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
        background(
            ZStack {
                MJ.page
                LinearGradient(colors: [MJ.accent.opacity(0.07), MJ.accent.opacity(0.0)], startPoint: .top, endPoint: .center)
            }
            .ignoresSafeArea()
        )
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

/// Resumen destacado de un periodo: la cifra principal y tres datos al lado, sobre el degradado de la marca.
struct HeroSummary: View {
    let title: LocalizedStringKey
    let value: String
    let items: [(title: LocalizedStringKey, value: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.8))
                Text(value)
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(item.value)
                            .font(.callout.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.16)))
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(MJ.brand))
        .shadow(color: MJ.accent.opacity(0.3), radius: 14, y: 6)
    }
}

/// Mosaico de acceso a una herramienta: icono sobre fondo de color, título y una línea de explicación.
struct ToolTile: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let systemImage: String
    let tint: Color

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(
                    LinearGradient(colors: [tint, tint.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mjCardBackground()
    }
}

/// Botón de acción en forma de tarjeta: icono de color, texto y, si es un menú, su flecha.
struct ActionTile: View {
    let title: LocalizedStringKey
    let systemImage: String
    var tint: Color = MJ.accent
    var showsChevron = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(
                    LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            Text(title)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
            Image(systemName: showsChevron ? "chevron.down" : "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mjCardBackground()
        .contentShape(Rectangle())
    }
}

/// Entrar o salir de base: el botón que toca ahora va relleno con la marca; el otro, apagado.
struct BaseButtonStyle: ButtonStyle {
    let active: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(active ? Color.white : Color.secondary)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(active ? AnyShapeStyle(MJ.brand) : AnyShapeStyle(Color.primary.opacity(0.07)))
            )
            .shadow(color: active ? MJ.accent.opacity(0.3) : .clear, radius: 8, y: 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
