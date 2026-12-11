import SwiftUI

struct RootView: View {
    @AppStorage(Prefs.onboardingDone) private var onboardingDone = false
    @State private var showSetup = false

    var body: some View {
        shell
        .tint(MJ.accent)
        .fontDesign(.rounded)
        .mjSheet(isPresented: $showSetup) {
            ShiftSetupView(isFirstRun: true)
        }
        .onAppear {
            if !onboardingDone { showSetup = true }
        }
        #if os(macOS)
        .frame(minWidth: 860, minHeight: 620)
        #endif
    }

    @ViewBuilder
    private var shell: some View {
        #if os(macOS)
        MacRootView()
        #else
        TabView {
            TodayView()
                .tabItem { Label("Hoy", systemImage: "clock") }
            CalendarView()
                .tabItem { Label("Calendario", systemImage: "calendar") }
            ReportView()
                .tabItem { Label("Informe", systemImage: "doc.text") }
            CalculatorsView()
                .tabItem { Label("Calculadoras", systemImage: "function") }
            SettingsView()
                .tabItem { Label("Ajustes", systemImage: "gearshape") }
        }
        #endif
    }
}

/// Cabecera con flechas para cambiar de mes. Avisa cuando el mes está bloqueado (versión gratuita).
struct MonthHeader: View {
    @Binding var month: Date
    let onLocked: () -> Void
    @EnvironmentObject private var pro: ProStore

    var body: some View {
        HStack {
            Button { move(-1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Mes anterior")
            Spacer()
            Text(month.formatted(.dateTime.month(.wide).year()).firstLetterUppercased)
                .font(.headline)
            Spacer()
            Button { move(1) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Mes siguiente")
        }
        .buttonStyle(.borderless)
    }

    private func move(_ delta: Int) {
        let calendar = Calendar.current
        guard let target = calendar.date(byAdding: .month, value: delta, to: month) else { return }
        let start = calendar.startOfMonth(for: target)
        if Access.isMonthAccessible(start, isPro: pro.isPro) {
            month = start
        } else {
            onLocked()
        }
    }
}
