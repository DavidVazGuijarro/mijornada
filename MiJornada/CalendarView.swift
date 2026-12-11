import SwiftUI
import SwiftData

struct CalendarView: View {
    @EnvironmentObject private var pro: ProStore
    private let reader = RulesReader()

    @Query(sort: \TimeEntry.start) private var entries: [TimeEntry]
    @Query private var marks: [DayMark]
    @Query(filter: #Predicate<Stop> { $0.kind == "rest" }) private var rests: [Stop]

    @State private var month = Calendar.current.startOfMonth(for: Date())
    @State private var selection: DaySelection?
    @State private var showPaywall = false

    private var rules: WorkRules { reader.rules }

    private var days: [DaySummary] {
        let calendar = Calendar.current
        let last = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: month) ?? month
        return Calc.summaries(from: month, to: last, entries: entries, marks: marks, rules: rules, rests: rests)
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

    var body: some View {
        let days = self.days
        let totals = Calc.totals(days)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        let today = Calendar.current.startOfDay(for: Date())

        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    MonthHeader(month: $month) { showPaywall = true }

                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Array(weekdayHeaders.enumerated()), id: \.offset) { _, symbol in
                            Text(symbol)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(0..<leadingBlanks, id: \.self) { _ in
                            Color.clear.frame(height: 48)
                        }
                        ForEach(days) { summary in
                            Button {
                                selection = DaySelection(date: summary.day)
                            } label: {
                                DayCell(summary: summary, isToday: summary.day == today)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent("Trabajado", value: Fmt.hm(totals.worked))
                        LabeledContent("Saldo del mes", value: Fmt.signed(totals.balance))
                        if totals.night > 0 {
                            LabeledContent("Nocturnas", value: Fmt.hm(totals.night))
                        }
                        if totals.extraDays > 0 {
                            LabeledContent("Jornadas extra", value: "\(totals.extraDays) · \(Fmt.euros(totals.extraAmount))")
                        }
                        if totals.vacationDays + totals.sickDays + totals.holidayDays > 0 {
                            LabeledContent(
                                "Vacaciones / baja / festivos",
                                value: "\(totals.vacationDays) / \(totals.sickDays) / \(totals.holidayDays)"
                            )
                        }
                    }
                    .font(.callout)
                    .padding()
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.1)))
                }
                .padding()
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Calendario")
            .sheet(item: $selection) { item in
                DayDetailView(day: item.date)
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
        }
    }
}

private struct DayCell: View {
    let summary: DaySummary
    let isToday: Bool

    private var background: Color {
        if summary.mark != nil { return Color.blue.opacity(0.15) }
        if summary.worked > 0 && !summary.isOpen {
            return summary.balance >= 0 ? Color.green.opacity(0.18) : Color.orange.opacity(0.2)
        }
        return Color.secondary.opacity(0.07)
    }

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
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 8).fill(background))
        .overlay {
            if isToday {
                RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
    }
}
