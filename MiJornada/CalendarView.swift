import SwiftUI
import SwiftData
import Charts

enum CalendarMode: String, CaseIterable, Identifiable {
    case month, week
    var id: String { rawValue }
}

struct CalendarView: View {
    @EnvironmentObject private var pro: ProStore
    private let reader = RulesReader()

    @Query(sort: \TimeEntry.start) private var entries: [TimeEntry]
    @Query private var marks: [DayMark]
    @Query(filter: #Predicate<Stop> { $0.kind == "rest" }) private var rests: [Stop]
    @Environment(\.modelContext) private var context

    @State private var month = Calendar.current.startOfMonth(for: Date())
    @State private var weekStart = CalendarView.weekStart(of: Date())
    @State private var mode: CalendarMode = .month
    @State private var selection: DaySelection?
    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    @State private var selecting = false
    @State private var picked: Set<Date> = []
    @State private var showPaywall = false

    private var rules: WorkRules { reader.rules }

    static func weekStart(of date: Date, calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    private var days: [DaySummary] {
        let calendar = Calendar.current
        let last = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: month) ?? month
        return Calc.summaries(from: month, to: last, entries: entries, marks: marks, rules: rules, rests: rests)
    }

    private var weekDays: [DaySummary] {
        let calendar = Calendar.current
        let last = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        return Calc.summaries(from: weekStart, to: last, entries: entries, marks: marks, rules: rules, rests: rests)
    }

    /// Mes al que pertenece la semana que se muestra (el del jueves, como el calendario ISO).
    private var weekMonthStart: Date {
        let calendar = Calendar.current
        let mid = calendar.date(byAdding: .day, value: 3, to: weekStart) ?? weekStart
        return calendar.startOfMonth(for: mid)
    }

    private var weekdayHeaders: [String] {
        let calendar = Calendar.current
        let symbols = calendar.shortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + calendar.firstWeekday - 1) % 7].firstLetterUppercased }
    }

    private var leadingBlanks: Int {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: month)
        return (weekday - calendar.firstWeekday + 7) % 7
    }

    /// Días de los que sale un turno hacia el día siguiente, y días a los que llega uno del día anterior.
    private var carry: (out: Set<Date>, into: Set<Date>) {
        let calendar = Calendar.current
        var out: Set<Date> = []
        var into: Set<Date> = []
        for entry in entries {
            guard let end = entry.end else { continue }
            let from = calendar.startOfDay(for: entry.start)
            let to = calendar.startOfDay(for: end)
            if to > from {
                out.insert(from)
                into.insert(to)
            }
        }
        return (out, into)
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 1000
            NavigationStack {
                Group {
                    if wide {
                        HStack(alignment: .top, spacing: 0) {
                            main(wide: true)
                                .frame(maxWidth: 660)
                            Divider()
                            DayDetailView(day: selectedDay, embedded: true)
                                .id(selectedDay)
                                .frame(minWidth: 380, maxWidth: .infinity)
                        }
                    } else {
                        main(wide: false)
                    }
                }
                .mjPageBackground()
                .navigationTitle("Calendario")
                .toolbar {
                    ToolbarItem {
                        Button {
                            selecting.toggle()
                            if !selecting { picked = [] }
                        } label: {
                            if selecting {
                                Text("Cancelar")
                            } else {
                                Label("Seleccionar", systemImage: "checkmark.circle")
                            }
                        }
                    }
                }
                .mjSheet(item: $selection) { item in
                    DayDetailView(day: item.date)
                }
                .mjSheet(isPresented: $showPaywall) {
                    PaywallView()
                }
                .onReceive(NotificationCenter.default.publisher(for: .mjMove)) { note in
                    guard let delta = note.userInfo?["delta"] as? Int else { return }
                    if mode == .month { shiftMonth(delta) } else { shiftWeek(delta) }
                }
            }
        }
    }

    // MARK: - Contenido principal

    private func main(wide: Bool) -> some View {
        let days = self.days
        let totals = Calc.totals(days)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        let today = Calendar.current.startOfDay(for: Date())
        let carry = self.carry

        return ScrollView {
            VStack(spacing: 14) {
                Picker("Vista", selection: $mode) {
                    Text("Mes").tag(CalendarMode.month)
                    Text("Semana").tag(CalendarMode.week)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: mode) {
                    if mode == .week { weekStart = Self.weekStart(of: selectedDay) }
                }

                totalsCard(totals)

                if mode == .month {
                  VStack(spacing: 12) {
                    MonthHeader(month: $month) { showPaywall = true }

                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Array(weekdayHeaders.enumerated()), id: \.offset) { _, symbol in
                            Text(symbol)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(0..<leadingBlanks, id: \.self) { _ in
                            Color.clear.frame(height: 56)
                        }
                        ForEach(days) { summary in
                            Button {
                                tap(summary.day, wide: wide)
                            } label: {
                                DayCell(
                                    summary: summary,
                                    status: DayStatus.of(summary, today: today, rules: rules),
                                    isToday: summary.day == today,
                                    isSelected: selecting ? picked.contains(summary.day) : (wide && summary.day == selectedDay),
                                    carryIn: carry.into.contains(summary.day),
                                    carryOut: carry.out.contains(summary.day),
                                    dailySeconds: rules.dailyHours * 3600
                                )
                            }
                            .buttonStyle(.plain)
                            .contextMenu { dayMenu(summary.day, wide: wide) }
                        }
                    }

                    legend(days: days, today: today)
                  }
                  .padding(14)
                  .mjCardBackground()
                } else {
                    VStack(spacing: 12) {
                        weekSection(wide: wide)
                    }
                    .padding(14)
                    .mjCardBackground()
                }

                if selecting { selectionBar }
            }
            .padding()
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
    }

    private func tap(_ day: Date, wide: Bool) {
        if selecting {
            if picked.contains(day) { picked.remove(day) } else { picked.insert(day) }
        } else {
            selectedDay = day
            if !wide { selection = DaySelection(date: day) }
        }
    }

    // MARK: - Totales

    private func totalsCard(_ totals: PeriodTotals) -> some View {
        VStack(spacing: 10) {
            HeroSummary(
                title: "Trabajado",
                value: Fmt.hm(totals.worked),
                items: [
                    (title: "Saldo del mes", value: Fmt.signed(totals.balance)),
                    (title: "Nocturnas", value: Fmt.hm(totals.night)),
                    (title: "Días trabajados", value: "\(totals.daysWorked)")
                ]
            )
            if totals.extraDays > 0 || totals.vacationDays + totals.sickDays + totals.holidayDays > 0 {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                    if totals.extraDays > 0 {
                        StatTile(title: "Jornadas extra", value: "\(totals.extraDays) · \(Fmt.euros(totals.extraAmount))", tint: .orange)
                    }
                    if totals.vacationDays + totals.sickDays + totals.holidayDays > 0 {
                        StatTile(
                            title: "Vacaciones / baja / festivos",
                            value: "\(totals.vacationDays) / \(totals.sickDays) / \(totals.holidayDays)",
                            tint: .red
                        )
                    }
                }
            }
        }
    }

    private func legend(days: [DaySummary], today: Date) -> some View {
        let statuses = days.map { DayStatus.of($0, today: today, rules: rules) }
        func count(_ status: DayStatus) -> Int { statuses.filter { $0 == status }.count }
        return HStack(spacing: 12) {
            legendItem(.worked, "Trabajados", count(.worked))
            legendItem(.absence, "Ausencias", count(.absence))
            legendItem(.extra, "Extra", count(.extra))
            legendItem(.pending, "Pendientes", count(.pending))
        }
        .frame(maxWidth: .infinity)
    }

    private func legendItem(_ status: DayStatus, _ title: LocalizedStringKey, _ count: Int) -> some View {
        VStack(spacing: 3) {
            Text(verbatim: "\(count)").font(.title3.weight(.semibold)).monospacedDigit()
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 3).fill(status.color.opacity(status.fillOpacity + 0.1)).frame(width: 12, height: 12)
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Semana

    private func shiftMonth(_ delta: Int) {
        let calendar = Calendar.current
        guard let target = calendar.date(byAdding: .month, value: delta, to: month) else { return }
        let start = calendar.startOfMonth(for: target)
        if Access.isMonthAccessible(start, isPro: pro.isPro) { month = start } else { showPaywall = true }
    }

    private func shiftWeek(_ delta: Int) {
        let calendar = Calendar.current
        guard let target = calendar.date(byAdding: .day, value: 7 * delta, to: weekStart) else { return }
        let monthOfTarget = calendar.startOfMonth(for: calendar.date(byAdding: .day, value: 3, to: target) ?? target)
        if Access.isMonthAccessible(monthOfTarget, isPro: pro.isPro) { weekStart = target } else { showPaywall = true }
    }

    @ViewBuilder
    private func weekSection(wide: Bool) -> some View {
        let calendar = Calendar.current
        let week = weekDays
        let weekTotal = week.reduce(0) { $0 + $1.worked }
        let monthLast = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: weekMonthStart) ?? weekMonthStart
        let monthTotal = Calc.summaries(from: weekMonthStart, to: monthLast, entries: entries, marks: marks, rules: rules, rests: rests)
            .reduce(0) { $0 + $1.worked }
        let weekNumber = calendar.component(.weekOfYear, from: calendar.date(byAdding: .day, value: 3, to: weekStart) ?? weekStart)
        let monthNumber = calendar.component(.month, from: weekMonthStart)
        let last = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        let dailyHours = rules.dailyHours

        HStack {
            Button { shiftWeek(-1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Semana anterior")
            Spacer()
            VStack(spacing: 2) {
                Text(LF("Semana %lld", weekNumber)).font(.headline)
                Text("\(weekStart.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button { shiftWeek(1) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Semana siguiente")
        }
        .buttonStyle(.borderless)

        Text(LF("semana %lld: %@ · mes %lld: %@", weekNumber, Fmt.hm(weekTotal), monthNumber, Fmt.hm(monthTotal)))
            .font(.callout.weight(.medium))
            .monospacedDigit()

        Chart {
            ForEach(week) { item in
                BarMark(
                    x: .value("Día", item.day, unit: .day),
                    y: .value("Horas", item.worked / 3600)
                )
                .foregroundStyle(item.worked >= dailyHours * 3600 ? Color.green : Color.yellow)
                .cornerRadius(4)
            }
            RuleMark(y: .value("Jornada", dailyHours))
                .foregroundStyle(Color.red)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
            RuleMark(y: .value("Media jornada", dailyHours / 2))
                .foregroundStyle(Color.blue)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow))
            }
        }
        .chartYAxisLabel("h")
        .frame(height: 220)

        VStack(spacing: 0) {
            ForEach(week) { item in
                Button {
                    tap(item.day, wide: wide)
                } label: {
                    HStack {
                        Text(item.day.formatted(.dateTime.weekday(.wide).day()).firstLetterUppercased)
                        Spacer()
                        if let mark = item.mark {
                            Label(mark.title, systemImage: mark.symbol).foregroundStyle(.secondary)
                        } else {
                            Text(item.worked > 0 ? Fmt.hm(item.worked) : "–")
                                .monospacedDigit()
                                .foregroundStyle(item.worked >= dailyHours * 3600 ? Color.green : .secondary)
                        }
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { dayMenu(item.day, wide: wide) }
                Divider()
            }
        }
    }

    // MARK: - Marcar días

    private var lastExtraAmount: Double {
        UserDefaults.standard.object(forKey: Prefs.lastExtraAmount) as? Double ?? 100
    }

    @ViewBuilder
    private func markButtons(_ targets: @escaping () -> [Date]) -> some View {
        ForEach(DayKind.allCases) { kind in
            Button {
                apply(kind, to: targets())
            } label: {
                Label(kind.title, systemImage: kind.symbol)
            }
        }
        Button(role: .destructive) {
            apply(nil, to: targets())
        } label: {
            Label("Quitar la marca", systemImage: "xmark.circle")
        }
    }

    @ViewBuilder
    private func dayMenu(_ day: Date, wide: Bool) -> some View {
        Button {
            selectedDay = day
            selection = DaySelection(date: day)
        } label: {
            Label("Abrir el día", systemImage: "square.and.pencil")
        }
        Menu {
            markButtons { [day] }
        } label: {
            Label("Marcar como", systemImage: "tag")
        }
        Button {
            copyPreviousShift(to: day)
        } label: {
            Label("Copiar el turno de ayer", systemImage: "doc.on.doc")
        }
    }

    private var selectionBar: some View {
        HStack {
            Text(LF("%lld días seleccionados", picked.count))
                .font(.callout)
            Spacer()
            Menu {
                markButtons { Array(picked) }
            } label: {
                Label("Marcar como", systemImage: "tag")
            }
            .disabled(picked.isEmpty)
            Button("Hecho") {
                selecting = false
                picked = []
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .mjCardBackground()
    }

    private func apply(_ kind: DayKind?, to targets: [Date]) {
        let calendar = Calendar.current
        let amount = lastExtraAmount
        for target in targets {
            let day = calendar.startOfDay(for: target)
            for mark in marks where calendar.startOfDay(for: mark.day) == day { context.delete(mark) }
            if let kind {
                context.insert(DayMark(day: day, kind: kind, amount: kind == .extra ? amount : 0))
            }
        }
        try? context.save()
        ShiftSync.refresh(context)
    }

    /// Copia los fichajes cerrados del día anterior a este día (misma hora, un día después). Solo si hoy no hay ninguno.
    private func copyPreviousShift(to target: Date) {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: target)
        guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { return }
        guard !entries.contains(where: { calendar.startOfDay(for: $0.start) == day }) else { return }
        for source in entries where calendar.startOfDay(for: source.start) == previous {
            guard let end = source.end,
                  let newStart = calendar.date(byAdding: .day, value: 1, to: source.start),
                  let newEnd = calendar.date(byAdding: .day, value: 1, to: end) else { continue }
            context.insert(TimeEntry(start: newStart, end: newEnd))
        }
        try? context.save()
        ShiftSync.refresh(context)
    }
}

private struct StatTile: View {
    let title: LocalizedStringKey
    let value: String
    var tint: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .mjCardBackground()
    }
}

/// Estado de un día en el calendario, que decide su color.
enum DayStatus {
    /// Día trabajado (verde fuerte).
    case worked
    /// Ausencia: vacaciones, baja o festivo (rojo).
    case absence
    /// Jornada extra (naranja).
    case extra
    /// Día laborable que todavía toca trabajar (verde flojo).
    case pending
    case none

    static func of(_ summary: DaySummary, today: Date, rules: WorkRules, calendar: Calendar = .current) -> DayStatus {
        if let mark = summary.mark { return mark == .extra ? .extra : .absence }
        if summary.worked > 0 || summary.registered > 0 || summary.isOpen { return .worked }
        if summary.day >= today, rules.isWorkingWeekday(calendar.component(.weekday, from: summary.day)) { return .pending }
        return .none
    }

    var color: Color {
        switch self {
        case .worked: return Color.green
        case .absence: return Color.red
        case .extra: return Color.orange
        case .pending: return Color.green
        case .none: return Color.secondary
        }
    }

    var fillOpacity: Double {
        switch self {
        case .worked: return 0.5
        case .absence: return 0.45
        case .extra: return 0.55
        case .pending: return 0.15
        case .none: return 0.07
        }
    }
}

private struct DayCell: View {
    let summary: DaySummary
    let status: DayStatus
    let isToday: Bool
    var isSelected = false
    var carryIn = false
    var carryOut = false
    var dailySeconds: TimeInterval = 8 * 3600

    private var background: Color { status.color.opacity(status.fillOpacity) }
    private let scale: TimeInterval = 12 * 3600

    var body: some View {
        VStack(spacing: 2) {
            Text(verbatim: "\(Calendar.current.component(.day, from: summary.day))")
                .font(.callout.weight(isToday ? .bold : .regular))
            if let kind = summary.mark {
                Image(systemName: kind.symbol).font(.caption2)
                if kind == .extra, summary.extraAmount > 0 {
                    Text(Fmt.euros(summary.extraAmount, compact: true)).font(.system(size: 9))
                }
            } else if summary.worked > 0 || summary.registered > 0 {
                HStack(spacing: 2) {
                    Text(Fmt.compact(summary.worked)).font(.caption2)
                    if summary.night > 0 {
                        Image(systemName: "moon.fill").font(.system(size: 8))
                    }
                }
            } else {
                Text(" ").font(.caption2)
            }
            hoursBar
        }
        .padding(.horizontal, 3)
        .padding(.top, 3)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(background))
        .overlay(alignment: .trailing) {
            if carryOut {
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary).padding(.trailing, 1)
            }
        }
        .overlay(alignment: .leading) {
            if carryIn {
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary).padding(.leading, 1)
            }
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.7), lineWidth: 2)
            } else if isToday {
                RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
    }

    /// Barra proporcional a las horas trabajadas, con una marca en las horas de la jornada.
    @ViewBuilder
    private var hoursBar: some View {
        if summary.worked > 0 {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule()
                        .fill(summary.worked >= dailySeconds ? Color.green : Color.yellow)
                        .frame(width: geo.size.width * min(1, summary.worked / scale))
                    Rectangle()
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: 1)
                        .offset(x: geo.size.width * min(1, dailySeconds / scale))
                }
            }
            .frame(height: 4)
        } else {
            Color.clear.frame(height: 4)
        }
    }
}
