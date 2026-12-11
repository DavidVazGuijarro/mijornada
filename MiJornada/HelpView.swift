import SwiftUI

/// Un tema de la ayuda: título, icono y párrafos. Las líneas que empiezan por "- " se muestran como viñetas.
private struct HelpTopic: Identifiable {
    let id: String
    let icon: String
    let tint: Color
    let title: String
    let lines: [String]
}

private let helpTopics: [HelpTopic] = [
    HelpTopic(id: "start", icon: "flag.checkered", tint: .green, title: "Primeros pasos", lines: [
        "Mi Jornada es un registro personal de tu tiempo de trabajo. Todo se guarda en tu dispositivo: no hay cuentas ni anuncios.",
        "- Ve a Ajustes > Jornada > Configurar turno y horario. Indica los días que trabajas, la hora de inicio y fin de tu turno, desde cuándo te pagan y tu descanso.",
        "- En Ajustes > Trabajo elige si trabajas en un centro fijo o con vehículo (conductor). El modo vehículo activa la base, los servicios, los viajes y el desglose del turno.",
        "- Si quieres que fiche solo, activa el fichaje automático y dibuja tu base en Bases y zonas. Concede el permiso de ubicación «Siempre» cuando iOS lo pida."
    ]),
    HelpTopic(id: "clock", icon: "play.circle", tint: MJ.accent, title: "Iniciar y terminar la jornada", lines: [
        "El botón grande de Hoy inicia y finaliza la jornada. El anillo que lo rodea se llena con las horas trabajadas frente a las previstas del día.",
        "- Si la jornada cuenta desde una hora fija (por ejemplo, desde las 20:00), el tiempo anterior queda registrado pero no se paga.",
        "- Si pulsas Iniciar antes de la hora de tu turno, en un día no laborable o en un día marcado como vacaciones o baja, la app te pide el motivo y lo guarda en el fichaje.",
        "- Al terminar la jornada recibes un resumen con las horas pagadas, registradas y nocturnas, los descansos y los servicios.",
        "- Con la jornada ya cerrada no puedes iniciar otra hasta la hora del siguiente turno. Si necesitas anotar algo antes, usa Añadir un registro."
    ]),
    HelpTopic(id: "driver", icon: "car", tint: .indigo, title: "Modo conductor", lines: [
        "Pensado para turnos con vehículo, como los de una empresa de VTC.",
        "- Entro en base y Salgo de base anotan tus llegadas y salidas. La jornada empieza a contar a la hora de inicio de tu turno aunque llegues antes.",
        "- Servicio, Vuelta a zona de trabajo y los descansos se marcan desde Hoy. Solo el descanso resta del tiempo pagado.",
        "- Viaje en curso graba el recorrido, la velocidad y las paradas del servicio. Al pulsar Viaje finalizado lo tienes en el detalle del día, con mapa y gráfica de velocidad.",
        "- Las paradas largas sin clasificar te preguntan qué han sido: descanso, trabajo o espera.",
        "- Registrar una incidencia abre un contador de incidencia. Ese tiempo cuenta como trabajado."
    ]),
    HelpTopic(id: "auto", icon: "location.circle", tint: .teal, title: "Detección automática de base", lines: [
        "La app puede anotar sola tus llegadas y salidas de base y avisarte con una notificación.",
        "- Dibuja tu base en el mapa (Ajustes > Trabajo > Bases y zonas). Un círculo puede coger una carretera cercana y dar entradas y salidas falsas; el contorno dibujado lo evita.",
        "- Si tu parking es subterráneo, incluye en el dibujo la rampa de entrada. Bajo tierra no hay GPS: el último punto con señal es el de la rampa.",
        "- Necesitas el permiso de ubicación «Siempre». Si falta, Hoy muestra un aviso naranja que te lleva a los Ajustes de iOS.",
        "- Aunque el sistema no avise, la app tiene una red de seguridad: si estás un rato parado junto a la base, anota la llegada y la salida con su hora real.",
        "- Ningún sistema es infalible. Por eso los botones manuales siguen en Hoy, y Añadir un registro permite corregir cualquier hora."
    ]),
    HelpTopic(id: "calendar", icon: "calendar", tint: .orange, title: "Calendario y días especiales", lines: [
        "El calendario muestra el mes o la semana con colores:",
        "- Verde fuerte: día trabajado. Verde claro: día laborable que aún toca trabajar.",
        "- Rojo: ausencia (vacaciones, baja o festivo). Naranja: jornada extra.",
        "Toca un día para ver y editar su detalle. Con Seleccionar puedes marcar varios días a la vez, y con un clic derecho o una pulsación larga copias el turno de ayer.",
        "Una jornada extra es un día, normalmente festivo, que te pagan a un importe fijo bruto. Márcalo como Jornada extra y escribe el importe."
    ]),
    HelpTopic(id: "breakdown", icon: "chart.bar.doc.horizontal", tint: .green, title: "Desglose del turno", lines: [
        "En modo vehículo, Hoy muestra el turno dividido como en la app de la empresa para que puedas contrastar sus gráficos con tus datos.",
        "- Presencia: tiempo total registrado. Descanso: tus descansos.",
        "- Incidencia vehículo: tiempo con una incidencia abierta. Sin vehículo: desde que empieza el turno hasta tu primera salida de base.",
        "- Repos. + limpieza: crédito fijo de 20 minutos por turno. Fuera de zona: tiempo fuera de la zona de trabajo sin servicio.",
        "- Efectiva: lo que queda de la presencia al restar todo lo anterior.",
        "Es una estimación: si una categoría no coincide con la de la empresa en un día concreto, anota la diferencia."
    ]),
    HelpTopic(id: "report", icon: "doc.text", tint: .red, title: "Informe y exportación", lines: [
        "En Informe ves el mes completo: horas pagadas, esperadas, saldo, nocturnas, horas extra y avisos de descanso según el Estatuto de los Trabajadores.",
        "- Exporta el mes en PDF (con tu nombre y empresa en la cabecera, para firmarlo) o en CSV.",
        "- El informe incluye las incidencias, las paradas y los viajes del mes.",
        "- En el Mac, el PDF se previsualiza en un panel lateral."
    ]),
    HelpTopic(id: "tools", icon: "function", tint: .purple, title: "Calculadoras", lines: [
        "- Vacaciones: días que llevas, cuántos te quedan y cuántos te corresponden según tu fecha de inicio de contrato.",
        "- Finiquito e indemnización: cálculo orientativo al terminar el contrato.",
        "- Nóminas: lee una nómina (PDF, foto o a mano) y comprueba que las cifras cuadran. La lectura se hace en tu dispositivo.",
        "Son cálculos con la regla general. Tu convenio o tu contrato pueden mejorarla: compara siempre con tu documentación."
    ]),
    HelpTopic(id: "data", icon: "externaldrive", tint: .gray, title: "Copias de seguridad y datos", lines: [
        "- Cada día la app hace una copia automática y guarda las últimas 14 en la carpeta de Mi Jornada de la app Archivos. Si esa carpeta está en iCloud Drive, también tienes la copia en la nube.",
        "- En Ajustes > Datos puedes hacer una copia ahora, exportar una copia a donde quieras e importar otra. Al importar no se borra nada: solo se añade lo que falta.",
        "- Las zonas y bases dibujadas van dentro de la copia. Es la forma de llevarlas del Mac al iPhone.",
        "- Borrar todos los datos elimina fichajes, incidencias, viajes y nóminas de este dispositivo. Hazlo después de una copia si quieres conservarlos."
    ]),
    HelpTopic(id: "privacy", icon: "lock.shield", tint: .blue, title: "Privacidad", lines: [
        "- Tus datos se guardan en tu dispositivo. No hay cuentas, anuncios ni analítica.",
        "- La ubicación solo se usa para detectar la base, las zonas y los viajes, y no sale del dispositivo.",
        "- Con la sincronización de iCloud (si la activas), tus datos viajan por tu propia cuenta de iCloud, sin pasar por ningún servidor del autor.",
        "- Puedes quitar los permisos de ubicación y notificaciones cuando quieras desde los Ajustes del sistema; la app sigue funcionando con los botones manuales."
    ]),
    HelpTopic(id: "faq", icon: "questionmark.bubble", tint: .pink, title: "Preguntas frecuentes", lines: [
        "No se anotó mi llegada o salida de base. ¿Qué hago?",
        "- Pulsa el botón manual en Hoy, o usa Añadir un registro > Entrada en base o Salida de base y pon la hora real. Comprueba que el permiso de ubicación es «Siempre».",
        "Me olvidé de fichar la salida.",
        "- Hoy te avisa si llevas más de 16 horas con un turno abierto. Pulsa Corregir o abre Editar el día y ajusta la hora de salida.",
        "Quiero cambiar la hora de un fichaje.",
        "- Toca el fichaje en Hoy o en el detalle del día y edítalo.",
        "¿Funciona en el Mac?",
        "- Sí, con la misma app. En el Mac puedes ver todo, dibujar bases y zonas, exportar informes y usar atajos de teclado. La detección automática de ubicación solo funciona en el iPhone.",
        "¿Por qué no se ven las zonas en mi iPhone?",
        "- Las zonas se guardan en cada dispositivo. Exporta una copia desde el Mac e impórtala en el iPhone."
    ]),
    HelpTopic(id: "keys", icon: "keyboard", tint: .brown, title: "Atajos de teclado (Mac)", lines: [
        "- ⌘I: iniciar o finalizar la jornada.",
        "- ⌘D: ir al día de hoy. ⇧⌘N: añadir un registro.",
        "- ⌘← y ⌘→: mes o semana anterior y siguiente en el Calendario.",
        "- ⌘1 a ⌘6: ir a Hoy, Calendario, Informe, Calculadoras, Ajustes o Ayuda.",
        "- El icono de la barra de menús muestra el contador de la jornada y deja iniciarla o terminarla sin abrir la ventana."
    ])
]

/// Ayuda de la app: temas desplegables con buscador.
struct HelpView: View {
    @State private var expanded: Set<String> = ["start"]
    @State private var query = ""

    private func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    private var topics: [HelpTopic] {
        let q = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !q.isEmpty else { return helpTopics }
        return helpTopics.filter { topic in
            fold(topic.title).contains(q) || topic.lines.contains { fold($0).contains(q) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                NavigationLink {
                    AboutView()
                } label: {
                    ActionTile(title: "Acerca de Mi Jornada", systemImage: "info", tint: MJ.accent)
                }
                .buttonStyle(.plain)

                if topics.isEmpty {
                    Text(verbatim: "No hay ningún tema con esa búsqueda.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.top, 24)
                }
                ForEach(topics) { topic in
                    card(topic)
                }
            }
            .padding()
            .macReadable(720)
        }
        .mjPageBackground()
        .navigationTitle("Ayuda")
        .searchable(text: $query, prompt: "Buscar en la ayuda")
    }

    private func isOpen(_ topic: HelpTopic) -> Bool {
        !query.isEmpty || expanded.contains(topic.id)
    }

    private func card(_ topic: HelpTopic) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if expanded.contains(topic.id) { expanded.remove(topic.id) } else { expanded.insert(topic.id) }
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: topic.icon)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(
                            LinearGradient(colors: [topic.tint, topic.tint.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                    Text(verbatim: topic.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen(topic) ? 180 : 0))
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen(topic) {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(topic.lines.enumerated()), id: \.offset) { _, line in
                        row(line)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .mjCardBackground()
    }

    @ViewBuilder
    private func row(_ line: String) -> some View {
        if line.hasPrefix("- ") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(Color.accentColor.opacity(0.7)).frame(width: 5, height: 5).offset(y: -2)
                Text(verbatim: String(line.dropFirst(2)))
                    .font(.callout)
                    .foregroundStyle(.primary.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(verbatim: line)
                .font(.callout.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Acerca de: la marca, la versión, quién la hace y los avisos.
struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 10) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 96, height: 96)
                        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(MJ.brand))
                        .shadow(color: MJ.accent.opacity(0.35), radius: 14, y: 6)
                    Text(verbatim: "Mi Jornada")
                        .font(.title.weight(.bold))
                    Text(verbatim: "Versión \(version)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(verbatim: "Tu jornada de trabajo, bajo control y en tu bolsillo.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)

                infoCard("Qué es", systemImage: "moon.stars", text: "Un registro personal de tu tiempo de trabajo: fichajes, descansos, incidencias, viajes y calculadoras laborales para España. Sirve para tener tus propios datos, con hora y lugar, cuando necesites contrastarlos.")

                infoCard("Privacidad", systemImage: "lock.shield", text: "Sin cuentas, sin anuncios y sin analítica. Tus datos y tu ubicación se quedan en tu dispositivo. Con la sincronización de iCloud, viajan por tu cuenta de iCloud.")

                infoCard("Aviso", systemImage: "info.circle", text: "Las cifras son estimaciones orientativas. No sustituyen el registro de la empresa ni el asesoramiento de un abogado, un sindicato o una gestoría. Tu convenio o tu contrato pueden mejorar la regla general.")

                VStack(alignment: .leading, spacing: 10) {
                    MJTitle("Autor", systemImage: "person")
                    Text(verbatim: "Hecho por David Vaz Guijarro, en Badalona.")
                        .font(.callout)
                    Link(destination: URL(string: "https://davidvazguijarro.es")!) {
                        Label { Text(verbatim: "davidvazguijarro.es") } icon: { Image(systemName: "globe") }
                    }
                    Link(destination: URL(string: "https://github.com/DavidVazGuijarro/mijornada")!) {
                        Label { Text(verbatim: "Código en GitHub") } icon: { Image(systemName: "chevron.left.forwardslash.chevron.right") }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .mjCardBackground()

                Text(verbatim: "Hecha con SwiftUI, SwiftData, MapKit y Swift Charts.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }
            .padding()
            .macReadable(620)
        }
        .mjPageBackground()
        .navigationTitle("Acerca de")
    }

    private func infoCard(_ title: String, systemImage: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label { Text(verbatim: title).font(.headline) } icon: {
                Image(systemName: systemImage).font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
            }
            Text(verbatim: text)
                .font(.callout)
                .foregroundStyle(.primary.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .mjCardBackground()
    }
}
